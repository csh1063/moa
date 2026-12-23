//
//  PhotoAnalysisService.swift
//  Data
//
//  Created by sanghyeon on 3/17/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Domain
import Vision
import CoreGraphics

public final class PhotoAnalysisService { // : @unchecked Sendable {

    private var removeKeywords: [String] = {
        let bundle = Bundle.module
        guard let url = bundle.url(forResource: "RemoveKeywords", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let array = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return array
    }()

    /// 얼굴로 인식은 됐지만 확신도가 낮은(그림/조각상/뒤통수 등 애매한) 감지를 걸러내는 기준
//    private let faceConfidenceThreshold: Float = 0.5

    public init() { }

    // MARK: - Public

    /// faces는 얼굴 임베딩 단계에 그대로 넘긴다 — 얼굴을 여기서 한 번만 찾고, 같은 결과를 라벨과 임베딩이 같이 쓴다
    public func analyze(image: CGImage) async throws -> (labels: [PhotoLabel], faces: [VNFaceObservation]) {
        let removeKeywords = self.removeKeywords
        return await withCheckedContinuation { continuation in
            // 4개 요청을 handler 하나로 같이 돌린다 — 요청마다 handler를 만들면 같은 이미지를 매번 다시 준비한다.
            // 동시에 몇 장을 돌릴지는 호출부(분석 동시 처리 수)가 정하므로 직렬 큐가 아닌 공용 큐에서 실행한다.
            DispatchQueue.global(qos: .userInitiated).async {
                let (classifyRequest, faceRequest, textRequest, barcodeRequest) = Self.makeRequests()

                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                do {
                    try handler.perform([classifyRequest, faceRequest, textRequest, barcodeRequest])
                } catch {
                    // 실패한 요청은 결과가 비어 있어 그 요청의 라벨만 빠진다
                    debugLog("Vision analyze 에러: \(error)")
                }

                let all = Self.classifyLabels(classifyRequest.results, removeKeywords: removeKeywords)
                    + Self.faceLabels(faceRequest.results)
                    + Self.textLabels(textRequest.results)
                    + Self.barcodeLabels(barcodeRequest.results)

                // 중복 제거 (같은 name이면 confidence 높은 것 유지)
                continuation.resume(returning: (Self.deduplicated(all), faceRequest.results ?? []))
            }
        }
    }

    // MARK: - Private
    private static func makeRequests() -> (VNClassifyImageRequest, VNDetectFaceLandmarksRequest, VNRecognizeTextRequest, VNDetectBarcodesRequest) {
        let classifyRequest = VNClassifyImageRequest()      // 방법 3 - Vision 분류기
        // 얼굴 찾기 + 눈코입 위치 — 직사각형 요청 대신 랜드마크 요청으로 찾아야 임베딩 단계가 다시 찾지 않고,
        // 라벨(has_people)과 임베딩이 같은 검출기 결과를 쓴다(두 검출기가 서로 다른 얼굴을 찾던 문제)
        let faceRequest = VNDetectFaceLandmarksRequest()
        let textRequest = VNRecognizeTextRequest()          // 방법 2 - 텍스트 감지
        textRequest.recognitionLevel = .fast  // 분류용이라 fast로 충분
        textRequest.minimumTextHeight = 0.05  // 높이 5% 미만 글자는 textLabels에서 어차피 버린다 — 처음부터 안 읽는다(1,290장 비교에서 라벨 차이 0장)
        let barcodeRequest = VNDetectBarcodesRequest()      // 방법 2 - 바코드 감지
        return (classifyRequest, faceRequest, textRequest, barcodeRequest)
    }

    /// Vision 이미지 분류기 (Apple 기본 - 더 다양한 카테고리)
    private static func classifyLabels(_ results: [VNClassificationObservation]?, removeKeywords: [String]) -> [PhotoLabel] {
        (results ?? [])
            .filter { $0.confidence >= 0.1 }
            .filter { !removeKeywords.contains($0.identifier) }
            .map { PhotoLabel(name: $0.identifier, confidence: Float($0.confidence)) }
    }

    /// 얼굴 감지
    private static func faceLabels(_ results: [VNFaceObservation]?) -> [PhotoLabel] {
        let validFaces = results?.filter {
            $0.boundingBox.width >= 0.05 && $0.boundingBox.height >= 0.05
            && $0.confidence >= 0.6
        } ?? []

        guard !validFaces.isEmpty else { return [] }

        var labels: [PhotoLabel] = []
        for (index, face) in validFaces.enumerated() {
            labels.append(PhotoLabel(name: "people_\(index)", confidence: face.confidence))
        }

        // 얼굴이 실제로 검출됐는지 — 장면 추정값인 "people"과는 다른 값이라 이름을 나눈다
        labels.append(PhotoLabel(name: "has_people", confidence: 1.0))

        // 다수 여부 (binary)
        if validFaces.count >= 2 {
            labels.append(PhotoLabel(name: "many_people", confidence: 1.0))
        }

        // 가장 큰 얼굴 기준 부각 정도
        if let maxFace = validFaces.max(by: {
            ($0.boundingBox.width * $0.boundingBox.height)
            < ($1.boundingBox.width * $1.boundingBox.height)
        }) {
            let area = maxFace.boundingBox.width * maxFace.boundingBox.height
            let focusConfidence = min(1.0, Float(sqrt(area)) * 3.5)
            labels.append(PhotoLabel(name: "person_focus", confidence: focusConfidence))
        }

        return labels
    }

    /// 텍스트 감지
    private static func textLabels(_ results: [VNRecognizedTextObservation]?) -> [PhotoLabel] {
        // OCR 신뢰도까지 본다 — 창문 격자 같은 영역이 글자로 세어지지 않게
        let confidences = results?.filter {
            $0.boundingBox.width >= 0.05 && $0.boundingBox.height >= 0.05
        }.compactMap { observation -> Float? in
            observation.topCandidates(1).first?.confidence
        }.filter { $0 >= 0.45 } ?? []

        guard !confidences.isEmpty else { return [] }

        // 텍스트 양에 따라 라벨 구분, 신뢰도는 실제 OCR 신뢰도 중 최고값 사용
        let label = confidences.count > 10 ? "document" : "text"
        let confidence = confidences.max() ?? 0
        return [PhotoLabel(name: label, confidence: confidence)]
    }

    /// Vision 점수는 크기와 무관하게 늘 1.0이라 사진에서 차지하는 크기로 점수를 매긴다 — 큰 쪽 변이 20% 이상이면 1.0
    private static func barcodeScore(_ observations: [VNBarcodeObservation]) -> Float {
        let side = observations.map { max($0.boundingBox.width, $0.boundingBox.height) }.max() ?? 0
        return Float(min(side / 0.2, 1))
    }

    /// 바코드 / QR코드 감지
    private static func barcodeLabels(_ results: [VNBarcodeObservation]?) -> [PhotoLabel] {
        // 해독 안 된 건 모양만 비슷한 오인식이라 버린다.
        let decoded = results?.filter { $0.payloadStringValue != nil } ?? []

        guard !decoded.isEmpty else { return [] }

        var labels = [PhotoLabel(name: "barcode", confidence: Self.barcodeScore(decoded))]
        let qrCodes = decoded.filter { $0.symbology == .qr }
        if !qrCodes.isEmpty {
            labels.append(PhotoLabel(name: "qrcode", confidence: Self.barcodeScore(qrCodes)))
        }
        return labels
    }

    /// 중복 라벨 제거 - 같은 name이면 confidence 높은 것 유지
    private static func deduplicated(_ labels: [PhotoLabel]) -> [PhotoLabel] {
        return Dictionary(grouping: labels, by: { $0.name })
            .compactMap { $0.value.max(by: { $0.confidence < $1.confidence }) }
            .sorted { $0.confidence > $1.confidence }
    }
}
