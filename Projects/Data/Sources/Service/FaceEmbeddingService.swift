//
//  FaceEmbeddingService.swift
//  Data
//
//  Created by sanghyeon on 5/18/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import CoreML
@preconcurrency import Vision // 라벨 단계가 찾은 얼굴(VNFaceObservation, 만든 뒤 안 바뀜)을 큐로 넘긴다
import CoreGraphics
import Foundation
import Domain
import UIKit
import Accelerate

public actor FaceEmbeddingService {

    private let inputSize = CGSize(width: 112, height: 112)

    // ArcFace 계열 표준 112x112 정렬 눈 좌표 — CGContext(좌하단 원점)에 그리므로 Y를 뒤집어 보관
    private let canonicalLeftEye = CGPoint(x: 38.2946, y: 112 - 51.6963)
    private let canonicalRightEye = CGPoint(x: 73.5318, y: 112 - 51.5014)

    private lazy var model: MLModel? = {
        guard let url = Bundle.module.url(forResource: "AdaFace_IR50", withExtension: "mlmodelc") else {
            debugLog("FaceEmbeddingService: AdaFace_IR50.mlmodelc를 찾을 수 없음")
            return nil
        }
        return try? MLModel(contentsOf: url, configuration: MLModelConfiguration())
    }()

    // 기본 모델 예측이 실패한 사진만 다시 시도하는 CPU+GPU 모델
    private lazy var fallbackModel: MLModel? = {
        guard let url = Bundle.module.url(forResource: "AdaFace_IR50", withExtension: "mlmodelc") else {
            return nil
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndGPU
        return try? MLModel(contentsOf: url, configuration: configuration)
    }()

    #if DEBUG
    private var timingLog = FaceTimingLog()
    #endif

    public init() { }

    // MARK: - Public

    /// faces는 라벨 단계에서 랜드마크 요청으로 찾은 얼굴 — 여기서 다시 찾지 않는다.
    /// 화질·정렬은 여러 장이 동시에 돌고, 모델 실행(runModel)만 actor 안에서 한 장씩 돈다
    public nonisolated func extractEmbeddings(from image: CGImage, faces: [VNFaceObservation]) async -> [FaceEmbedding] {
        #if DEBUG
        let startedAt = Date()
        #endif
        // 화질·정렬은 동기 계산이라 동시 처리용 스레드를 막지 않게 별도 큐에서 돌린다
        let prepared = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: self.prepareFaces(faces, in: image))
            }
        }

        var embeddings: [FaceEmbedding] = []
        #if DEBUG
        let modelStartedAt = Date()
        #endif
        for face in prepared.faces {
            guard let embedding = await runModel(on: face.modelInput) else { continue }
            // 안경(선글라스) 판별은 뺐다 — 원래 이유였던 인식 문제는 정렬 좌표 버그였다.
            // 저장 구조와 클러스터링 필터(hasGlasses == false)는 그대로 두고 값만 false로 넣는다
            embeddings.append(FaceEmbedding(embedding: embedding, boundingBox: face.observation.boundingBox, hasGlasses: false, captureQuality: face.captureQuality))
        }

        #if DEBUG
        await recordTiming(faces: prepared.faces.count, quality: prepared.qualitySeconds, align: prepared.alignSeconds,
                           model: Date().timeIntervalSince(modelStartedAt), total: Date().timeIntervalSince(startedAt))
        #endif
        return embeddings
    }

    private struct PreparedFaces {
        var faces: [(observation: VNFaceObservation, captureQuality: Float, modelInput: CGImage)] = []
        var qualitySeconds: Double = 0
        var alignSeconds: Double = 0
    }

    private nonisolated func prepareFaces(_ faces: [VNFaceObservation], in image: CGImage) -> PreparedFaces {
        var result = PreparedFaces()
        let startedAt = Date()
        let candidates = qualifiedFaces(faces, in: image)
        result.qualitySeconds = Date().timeIntervalSince(startedAt)
        for (observation, captureQuality) in candidates {
            if let modelInput = alignedFace(from: image, observation: observation) {
                result.faces.append((observation, captureQuality, modelInput))
            }
        }
        result.alignSeconds = Date().timeIntervalSince(startedAt) - result.qualitySeconds
        return result
    }

    #if DEBUG
    private func recordTiming(faces: Int, quality: Double, align: Double, model: Double, total: Double) {
        timingLog.record(faces: faces, quality: quality, align: align, model: model, total: total)
    }
    #endif

    // MARK: - Private: Detection

    /// 크기·각도·잘림·랜드마크 조건을 먼저 거르고, 남은 얼굴만 화질을 잰다(화질 요청에 얼굴을 넘겨 다시 찾지 않게)
    private nonisolated func qualifiedFaces(_ faces: [VNFaceObservation], in image: CGImage) -> [(observation: VNFaceObservation, captureQuality: Float)] {
        let shaped = faces.filter { observation in
            observation.boundingBox.width >= 0.05 && observation.boundingBox.height >= 0.05
                && observation.confidence >= 0.6
                && abs(observation.yaw?.floatValue ?? 1.0) < 0.9
                && observation.boundingBox.width * CGFloat(image.width) >= 100.0
                && !isFaceTruncated(observation.boundingBox)
                && hasCompleteLandmarks(observation)
        }
        guard !shaped.isEmpty else { return [] }

        // 랜드마크 confidence는 거의 항상 1.0이라 얼굴 품질은 따로 요청해서 쓴다
        let qualityRequest = VNDetectFaceCaptureQualityRequest()
        qualityRequest.inputFaceObservations = shaped
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([qualityRequest])
        } catch {
            debugLog("FaceEmbeddingService 화질 요청 에러: \(error)")
            return []
        }
        let qualityObservations = qualityRequest.results ?? []
        return shaped.compactMap { observation in
            let quality = matchedFaceCaptureQuality(for: observation.boundingBox, in: qualityObservations) ?? 0
            return quality >= 0.2 ? (observation, quality) : nil
        }
    }

    // 결과 순서에 기대지 않고 가장 많이 겹치는 것으로 매칭한다
    private nonisolated func matchedFaceCaptureQuality(for boundingBox: CGRect, in qualityObservations: [VNFaceObservation]) -> Float? {
        qualityObservations
            .filter { $0.boundingBox.intersects(boundingBox) }
            .max(by: {
                let areaA = $0.boundingBox.intersection(boundingBox).width * $0.boundingBox.intersection(boundingBox).height
                let areaB = $1.boundingBox.intersection(boundingBox).width * $1.boundingBox.intersection(boundingBox).height
                return areaA < areaB
            })
            .flatMap { $0.faceCaptureQuality }
    }

    // MARK: - Private: Embedding

    /// 모델 입력(112x112 정렬 얼굴) 만들기
    private nonisolated func alignedFace(from image: CGImage, observation: VNFaceObservation) -> CGImage? {
        // 정식 정렬(회전+스케일+이동)이 되면 그걸 쓰고, 랜드마크가 부족하면 회전+crop+resize
        if let landmarks = observation.landmarks,
           let canonical = alignToCanonical(image: image, boundingBox: observation.boundingBox, landmarks: landmarks) {
            return canonical
        }
        let alignedImage: CGImage
        if let landmarks = observation.landmarks {
            alignedImage = alignFace(image: image, landmarks: landmarks, boundingBox: observation.boundingBox) ?? image
        } else {
            alignedImage = image
        }
        guard let fallbackCropped = cropFace(from: alignedImage, boundingBox: observation.boundingBox) else { return nil }
        return resize(image: fallbackCropped, to: inputSize)
    }

    // MARK: - Private: Alignment (구조 개편)

    // 두 눈을 기준 좌표에 맞춰 회전+스케일+이동을 한 번에 정규화하고 원본에서 바로 112x112로 워프한다
    private nonisolated func alignToCanonical(image: CGImage, boundingBox: CGRect, landmarks: VNFaceLandmarks2D) -> CGImage? {
        guard let leftPupil = landmarks.leftPupil ?? landmarks.leftEye,
              let rightPupil = landmarks.rightPupil ?? landmarks.rightEye,
              !leftPupil.normalizedPoints.isEmpty, !rightPupil.normalizedPoints.isEmpty else {
            return nil
        }

        let imageWidth = CGFloat(image.width)
        let imageHeight = CGFloat(image.height)

        // 랜드마크(boundingBox 기준 0~1, 좌하단 원점) → 원본 픽셀 좌표. CGContext에 바로 쓰므로 Y를 뒤집지 않는다
        func toOriginalPixel(_ point: CGPoint) -> CGPoint {
            let actualX = (boundingBox.minX + (point.x * boundingBox.width)) * imageWidth
            let actualY = (boundingBox.minY + (point.y * boundingBox.height)) * imageHeight
            return CGPoint(x: actualX, y: actualY)
        }

        let leftEye = averagePoint(of: leftPupil.normalizedPoints, transform: toOriginalPixel)
        let rightEye = averagePoint(of: rightPupil.normalizedPoints, transform: toOriginalPixel)

        let srcDx = rightEye.x - leftEye.x
        let srcDy = rightEye.y - leftEye.y
        let srcMagSq = srcDx * srcDx + srcDy * srcDy
        guard srcMagSq > 0 else { return nil }

        let dstDx = canonicalRightEye.x - canonicalLeftEye.x
        let dstDy = canonicalRightEye.y - canonicalLeftEye.y

        // (kx, ky) = 두 눈 벡터를 기준 벡터에 맞추는 복소수 곱(회전 + 스케일)
        let kx = (dstDx * srcDx + dstDy * srcDy) / srcMagSq
        let ky = (dstDy * srcDx - dstDx * srcDy) / srcMagSq

        // leftEye를 canonicalLeftEye로 옮기는 이동값
        let tx = canonicalLeftEye.x - (kx * leftEye.x - ky * leftEye.y)
        let ty = canonicalLeftEye.y - (ky * leftEye.x + kx * leftEye.y)

        let transform = CGAffineTransform(a: kx, b: ky, c: -ky, d: kx, tx: tx, ty: ty)

        let outputSize = Int(inputSize.width)
        guard let context = CGContext(
            data: nil,
            width: outputSize,
            height: outputSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        context.concatenate(transform)
        context.draw(image, in: CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))

        return context.makeImage()
    }

    private nonisolated func alignFace(image: CGImage, landmarks: VNFaceLandmarks2D, boundingBox: CGRect) -> CGImage? {
        guard let leftPupil = landmarks.leftPupil ?? landmarks.leftEye,
              let rightPupil = landmarks.rightPupil ?? landmarks.rightEye else {
            return nil
        }

        let imageWidth = CGFloat(image.width)
        let imageHeight = CGFloat(image.height)

        // rotateImage도 CGContext 기반이라 좌하단 원점(Y 위로 증가) 좌표가 필요하다 — Y를 뒤집으면 안 된다.
        func toOriginalPixel(_ point: CGPoint) -> CGPoint {
            let actualX = (boundingBox.minX + (point.x * boundingBox.width)) * imageWidth
            let actualY = (boundingBox.minY + (point.y * boundingBox.height)) * imageHeight
            return CGPoint(x: actualX, y: actualY)
        }

        let leftCenter = averagePoint(of: leftPupil.normalizedPoints, transform: toOriginalPixel)
        let rightCenter = averagePoint(of: rightPupil.normalizedPoints, transform: toOriginalPixel)

        let dx = rightCenter.x - leftCenter.x
        let dy = rightCenter.y - leftCenter.y
        let angle = atan2(dy, dx)

        guard abs(angle) > .pi / 180 else { return image }

        // 얼굴 중앙 지점을 축으로 삼아 원본을 회전시킵니다.
        let faceCenterX = (boundingBox.minX + boundingBox.width / 2) * imageWidth
        let faceCenterY = (boundingBox.minY + boundingBox.height / 2) * imageHeight

        return rotateImage(image, by: -angle, around: CGPoint(x: faceCenterX, y: faceCenterY))
    }

    private nonisolated func averagePoint(
        of points: [CGPoint],
        transform: (CGPoint) -> CGPoint
    ) -> CGPoint {
        guard !points.isEmpty else { return .zero }
        let transformed = points.map(transform)
        let sum = transformed.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / CGFloat(points.count), y: sum.y / CGFloat(points.count))
    }

    private nonisolated func rotateImage(_ image: CGImage, by angle: CGFloat, around center: CGPoint) -> CGImage? {
        let width = image.width
        let height = image.height

        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        guard let ctx = context else { return nil }

        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        ctx.translateBy(x: -center.x, y: -center.y)

        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    // MARK: - Private: Crop / Resize
    
    private nonisolated func cropFace(from image: CGImage, boundingBox: CGRect) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)

        let scale: CGFloat = 1.3
        let expandedWidth = boundingBox.width * scale
        let expandedHeight = boundingBox.height * scale
        let expandedX = boundingBox.minX - (expandedWidth - boundingBox.width) / 2
        let expandedY = boundingBox.minY - (expandedHeight - boundingBox.height) / 2

        let clampedX = max(0, expandedX)
        let clampedY = max(0, expandedY)
        let clampedWidth = min(expandedWidth, 1.0 - clampedX)
        let clampedHeight = min(expandedHeight, 1.0 - clampedY)

        let rect = CGRect(
            x: clampedX * width,
            y: (1.0 - clampedY - clampedHeight) * height,
            width: clampedWidth * width,
            height: clampedHeight * height
        )
        return image.cropping(to: rect)
    }

    private nonisolated func resize(image: CGImage, to size: CGSize) -> CGImage? {
        let context = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        context?.draw(image, in: CGRect(origin: .zero, size: size))
        return context?.makeImage()
    }

    // MARK: - Private: Model
    
    private func runModel(on image: CGImage) -> [Float]? {
        #if DEBUG
        let startedAt = Date()
        defer { timingLog.modelRun += Date().timeIntervalSince(startedAt) }
        #endif
        guard let model else { return nil }
        
        guard let input = try? MLDictionaryFeatureProvider(dictionary: [
            "face_image": MLFeatureValue(cgImage: image, pixelsWide: 112, pixelsHigh: 112, pixelFormatType: kCVPixelFormatType_32BGRA, options: nil)
        ]) else { return nil }

        let output: MLFeatureProvider
        do {
            output = try model.prediction(from: input)
        } catch {
            // 수만 장 처리하는 중 순간적으로 나는 문제일 수 있어서, 같은(ANE 포함) 모델로 한 번 더 시도
            debugLog("⚠️ FaceEmbeddingService model.prediction 실패, 같은 모델로 재시도: \(error)")
            if let retried = try? model.prediction(from: input) {
                output = retried
            } else {
                // 그래도 안 되면 CPU+GPU 전용 모델로 마지막 시도
                debugLog("⚠️ FaceEmbeddingService 재시도 실패, CPU+GPU로 재시도")
                guard let fallbackModel, let fallbackRetried = try? fallbackModel.prediction(from: input) else {
                    debugLog("⚠️ FaceEmbeddingService 모든 재시도 실패 (임베딩 유실됨)")
                    return nil
                }
                output = fallbackRetried
            }
        }

        guard let multiArray = output.featureValue(for: "embedding")?.multiArrayValue else {
            return nil
        }

        let count = multiArray.count
        var result = [Float](repeating: 0, count: count)
        for i in 0..<count {
            result[i] = multiArray[i].floatValue
        }
        return l2Normalize(result)
    }

    // 💡 해결책 3: Accelerate 하드웨어 연산으로 교체하여 속도 극대화
    private func l2Normalize(_ vector: [Float]) -> [Float] {
        var normSquared: Float = 0
        vDSP_svesq(vector, 1, &normSquared, vDSP_Length(vector.count))
        let norm = sqrt(normSquared)
        
        guard norm > 0 else { return vector }
        var result = [Float](repeating: 0, count: vector.count)
        var n = norm
        vDSP_vsdiv(vector, 1, &n, &result, 1, vDSP_Length(vector.count))
        return result
    }

    private func isBabyFace(in image: CGImage) -> Bool {
        let request = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])

        do {
            try handler.perform([request])
        } catch {
            return false
        }

        let babyIdentifiers: Set<String> = ["baby"]

        return request.results?.contains {
            babyIdentifiers.contains($0.identifier) && $0.confidence >= 0.25
        } ?? false
    }

    private nonisolated func isFaceTruncated(_ boundingBox: CGRect) -> Bool {
        let margin: CGFloat = 0.02
        return boundingBox.minX < margin ||
               boundingBox.minY < margin ||
               boundingBox.maxX > 1.0 - margin ||
               boundingBox.maxY > 1.0 - margin
    }

    private nonisolated func hasCompleteLandmarks(_ observation: VNFaceObservation) -> Bool {
        guard let landmarks = observation.landmarks else { return false }
        return landmarks.leftEye != nil &&
               landmarks.rightEye != nil &&
               landmarks.nose != nil &&
               landmarks.outerLips != nil
    }
}

#if DEBUG
/// 얼굴 처리 측정 — 장당 시간 중 모델은 actor 차례 기다린 시간까지 포함, 모델 실행 누적은 actor가 실제로 일한 시간(사진 분석 경과와 비슷하면 아직 병목)
private struct FaceTimingLog {
    var photos = 0
    var faces = 0
    var quality: Double = 0
    var align: Double = 0
    var model: Double = 0
    var total: Double = 0
    var modelRun: Double = 0

    mutating func record(faces count: Int, quality q: Double, align a: Double, model m: Double, total t: Double) {
        photos += 1
        faces += count
        quality += q
        align += a
        model += m
        total += t
        guard photos % 500 == 0 else { return }
        func ms(_ value: Double) -> String { String(format: "%.0fms", value * 1000 / Double(photos)) }
        debugLog("⏱️ [얼굴 측정] \(photos)장(얼굴 \(faces)개) — 장당 \(ms(total)) = 화질 \(ms(quality)) + 정렬 \(ms(align)) + 모델(대기 포함) \(ms(model)) / 모델 실행 누적 \(String(format: "%.1f", modelRun))초")
    }
}
#endif
