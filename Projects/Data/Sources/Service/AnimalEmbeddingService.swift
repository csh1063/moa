//
//  AnimalEmbeddingService.swift
//  Data
//
//  Created by sanghyeon on 7/19/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//
//  FaceEmbeddingService와 같은 역할을 동물(개/고양이)에 대해 한다. 다른 점은:
//  - 탐지: VNRecognizeAnimalsRequest (바운딩 박스 + 종 라벨만 줌, 랜드마크 없음)
//  - 정렬: 랜드마크가 없어서 눈 좌표 기반 정렬(alignToCanonical)이 불가능 — 크롭 + 리사이즈만 한다
//  - 종·거르기: iOS 인식은 개/고양이 두 가지만 알아서 소를 개로, 흰 개를 고양이로 보기도 한다 — 상자를 FastViT로 다시 보고 정한다
//  - 대표 사진 점수: 화질 API가 없어서 FastViT 개·고양이 점수 × √상자넓이로 대신한다
//  - 모델: AnimalReID_DINOv2 (384차원, 입력 224x224) — AdaFace_IR50과 마찬가지로 원시 임베딩을 반환하고
//    L2 정규화는 여기서 Accelerate로 처리한다 (모델 출력 자체는 정규화 전 상태)

import CoreML
import Vision
import CoreGraphics
import Foundation
import Domain
import Accelerate

public actor AnimalEmbeddingService {

    private let inputSize = CGSize(width: 224, height: 224)

    private lazy var model: MLModel? = {
        guard let url = Bundle.module.url(forResource: "AnimalReID_DINOv2", withExtension: "mlmodelc") else {
            debugLog("AnimalEmbeddingService: AnimalReID_DINOv2.mlmodelc를 찾을 수 없음")
            return nil
        }
        return try? MLModel(contentsOf: url, configuration: MLModelConfiguration())
    }()

    private lazy var fallbackModel: MLModel? = {
        guard let url = Bundle.module.url(forResource: "AnimalReID_DINOv2", withExtension: "mlmodelc") else {
            return nil
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndGPU
        return try? MLModel(contentsOf: url, configuration: configuration)
    }()

    private lazy var speciesClassifier = AnimalSpeciesClassifier()

    public init() { }

    // MARK: - Public

    public func extractEmbeddings(from image: CGImage) async -> [AnimalEmbedding] {
        guard let observations = detectAnimals(in: image), !observations.isEmpty else {
            return []
        }

        var embeddings: [AnimalEmbedding] = []
        for (index, observation) in observations.enumerated() {
            let otherBoxes = observations.enumerated()
                .filter { $0.offset != index }
                .map { $0.element.boundingBox }
            if let embedding = extractEmbedding(from: image, observation: observation, otherBoxes: otherBoxes) {
                embeddings.append(embedding)
            }
        }
        return embeddings
    }

    // MARK: - Private: Detection

    private struct AnimalDetection {
        let boundingBox: CGRect
    }

    private func detectAnimals(in image: CGImage) -> [AnimalDetection]? {
        let request = VNRecognizeAnimalsRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            return request.results?.compactMap { observation -> AnimalDetection? in
                // 여기 종 판단은 위치 거르기에만 쓴다 — 종은 FastViT로 다시 정한다
                guard let topLabel = observation.labels.first,
                      topLabel.identifier == VNAnimalIdentifier.dog.rawValue || topLabel.identifier == VNAnimalIdentifier.cat.rawValue,
                      topLabel.confidence >= 0.6,
                      observation.boundingBox.width >= 0.05 && observation.boundingBox.height >= 0.05,
                      observation.boundingBox.width * CGFloat(image.width) >= 100.0
                else { return nil }
                return AnimalDetection(boundingBox: observation.boundingBox)
            }
        } catch {
            debugLog("AnimalEmbeddingService detectAnimals 에러: \(error)")
            return nil
        }
    }

    // MARK: - Private: Embedding

    private func extractEmbedding(from image: CGImage, observation: AnimalDetection, otherBoxes: [CGRect]) -> AnimalEmbedding? {
        let box = observation.boundingBox
        // 동물 점수가 낮거나 개·고양이 둘 다 약하면(인형·소 등) 저장하지 않는다
        guard let classified = speciesClassifier.classify(image: image, boundingBox: box),
              let species = classified.species.flatMap(AnimalSpecies.init(rawValue:)),
              let cropped = cropAnimal(from: image, boundingBox: box, otherBoxes: otherBoxes),
              let resized = resize(image: cropped, to: inputSize),
              let embedding = runModel(on: resized) else {
            return nil
        }
        // 대표 사진 점수 — 개·고양이로 또렷하게 보일수록, 크게 나올수록 높다(넓이는 √로 눌러 크기만으로 이기지 않게)
        let coverScore = max(classified.dogScore, classified.catScore) * (box.width * box.height).squareRoot()
        return AnimalEmbedding(
            embedding: embedding,
            boundingBox: box,
            species: species,
            detectionConfidence: Float(coverScore)
        )
    }

    // MARK: - Private: Crop / Resize

    /// 동물 상자를 긴 변에 맞춘 정사각형으로 넓혀 자른다(빈 곳 대신 실제 주변 배경) — 비율 무시하고 224×224로 늘리면 누운 고양이 같은 납작한 상자가 찌그러진다
    /// 다른 동물 쪽으로는 넓히지 않고, 사진 끝에 걸리면 안쪽으로 민다 — 그래서 가끔 완전한 정사각형이 아닐 수 있다
    private func cropAnimal(from image: CGImage, boundingBox: CGRect, otherBoxes: [CGRect] = []) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        // 정사각형은 픽셀 기준이라 픽셀 좌표로 계산한다(원점 좌하단, Vision과 같음)
        func toPixels(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX * width, y: rect.minY * height, width: rect.width * width, height: rect.height * height)
        }
        let box = toPixels(boundingBox)
        let side = max(box.width, box.height)
        let cropWidth = min(side, width)
        let cropHeight = min(side, height)

        var minX = box.midX - cropWidth / 2
        var maxX = box.midX + cropWidth / 2
        var minY = box.midY - cropHeight / 2
        var maxY = box.midY + cropHeight / 2
        if minX < 0 { maxX -= minX; minX = 0 }
        if maxX > width { minX -= maxX - width; maxX = width }
        if minY < 0 { maxY -= minY; minY = 0 }
        if maxY > height { minY -= maxY - height; maxY = height }
        let boundingBox = box

        // 다른 동물 쪽으로는 마진을 늘리지 않는다(섞이면 임베딩이 오염된다) — 탐지 박스보다 줄이지도 않는다
        for other in otherBoxes.map(toPixels) {
            let dx = other.midX - boundingBox.midX
            let dy = other.midY - boundingBox.midY

            if abs(dx) >= abs(dy) {
                if dx > 0 {
                    let boundary = max(boundingBox.maxX, (boundingBox.maxX + other.minX) / 2)
                    maxX = min(maxX, boundary)
                } else {
                    let boundary = min(boundingBox.minX, (boundingBox.minX + other.maxX) / 2)
                    minX = max(minX, boundary)
                }
            } else {
                if dy > 0 {
                    let boundary = max(boundingBox.maxY, (boundingBox.maxY + other.minY) / 2)
                    maxY = min(maxY, boundary)
                } else {
                    let boundary = min(boundingBox.minY, (boundingBox.minY + other.maxY) / 2)
                    minY = max(minY, boundary)
                }
            }
        }

        minX = max(0, minX)
        minY = max(0, minY)
        maxX = min(width, maxX)
        maxY = min(height, maxY)

        // CGImage는 원점이 좌상단이라 세로를 뒤집는다
        let rect = CGRect(x: minX, y: height - maxY, width: maxX - minX, height: maxY - minY)
        return image.cropping(to: rect)
    }

    private func resize(image: CGImage, to size: CGSize) -> CGImage? {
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
        guard let model else { return nil }

        guard let input = try? MLDictionaryFeatureProvider(dictionary: [
            "animal_image": MLFeatureValue(cgImage: image, pixelsWide: 224, pixelsHigh: 224, pixelFormatType: kCVPixelFormatType_32BGRA, options: nil)
        ]) else { return nil }

        let output: MLFeatureProvider
        do {
            output = try model.prediction(from: input)
        } catch {
            debugLog("⚠️ AnimalEmbeddingService model.prediction 실패, 같은 모델로 재시도: \(error)")
            if let retried = try? model.prediction(from: input) {
                output = retried
            } else {
                debugLog("⚠️ AnimalEmbeddingService 재시도 실패, CPU+GPU로 재시도")
                guard let fallbackModel, let fallbackRetried = try? fallbackModel.prediction(from: input) else {
                    debugLog("⚠️ AnimalEmbeddingService 모든 재시도 실패 (임베딩 유실됨)")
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
}
