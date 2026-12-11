//
//  AnimalSpeciesClassifier.swift
//  Data
//
//  동물 상자 영역만 FastViT-T8(ImageNet 1,000종 분류, Apple ASCL)에 넣어 종을 판단한다.
//  VNRecognizeAnimalsRequest는 개/고양이 두 가지만 알아서 소를 개로, 강아지를 고양이로 자주 본다 — 위치만 그쪽에서 받고 종은 여기서 정한다.
//

import Foundation
import CoreML
import Vision
import Domain

public struct AnimalSpeciesResult: Sendable {
    /// dog / cat — 동물 점수 합이 기준 이하이거나 개·고양이 점수가 둘 다 기준 이하면 nil(인형·털옷·다른 동물 등)
    public let species: String?
    /// 개 품종 점수 합
    public let dogScore: Double
    /// 집고양이 점수 합
    public let catScore: Double
    /// 동물 전체(ImageNet 0~397번) 점수 합
    public let animalScore: Double
    /// 점수 높은 순 상위 몇 개 (이름, 점수)
    public let top: [(String, Double)]
}

public final class AnimalSpeciesClassifier: @unchecked Sendable {

    // ImageNet 순서: 151~268 개 품종, 281~285 집고양이, 0~397 동물(물고기·새·파충류·포유류 등)
    private static let dogRange = 151...268
    private static let catRange = 281...285
    private static let animalRange = 0...397

    private let model: VNCoreMLModel?
    private let dogLabels: Set<String>
    private let catLabels: Set<String>
    private let animalLabels: Set<String>

    public init() {
        guard let url = Bundle.module.url(forResource: "FastViTT8F16", withExtension: "mlmodelc"),
              let mlModel = try? MLModel(contentsOf: url, configuration: MLModelConfiguration()) else {
            debugLog("AnimalSpeciesClassifier: FastViTT8F16.mlmodelc를 불러오지 못함")
            model = nil
            dogLabels = []; catLabels = []; animalLabels = []
            return
        }
        let labels = (mlModel.modelDescription.classLabels as? [String]) ?? []
        func labelSet(_ range: ClosedRange<Int>) -> Set<String> {
            Set(range.filter { $0 < labels.count }.map { labels[$0] })
        }
        model = try? VNCoreMLModel(for: mlModel)
        dogLabels = labelSet(Self.dogRange)
        catLabels = labelSet(Self.catRange)
        animalLabels = labelSet(Self.animalRange)
        debugLog("AnimalSpeciesClassifier: 라벨 \(labels.count)개 / 개 \(dogLabels.count) / 고양이 \(catLabels.count) / 동물 \(animalLabels.count)")
    }

    /// boundingBox는 Vision 정규화 좌표(원점 좌하단) — 탐지 때와 같은 이미지(cgImage, 방향 정보 없이)를 넣어야 맞는다
    public func classify(image: CGImage, boundingBox: CGRect, minimumScore: Double = 0.3) -> AnimalSpeciesResult? {
        guard let model else { return nil }
        let request = VNCoreMLRequest(model: model)
        request.regionOfInterest = boundingBox.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        // 상자 비율이 제각각이라 자르지 않고 늘려서 넣는다(가운데 자르기는 머리·꼬리가 잘릴 수 있음)
        request.imageCropAndScaleOption = .scaleFill
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            debugLog("AnimalSpeciesClassifier: 분류 실패 \(error)")
            return nil
        }
        let results = (request.results as? [VNClassificationObservation]) ?? []

        var dogScore = 0.0, catScore = 0.0, animalScore = 0.0
        for result in results {
            let score = Double(result.confidence)
            if dogLabels.contains(result.identifier) {
                dogScore += score
            } else if catLabels.contains(result.identifier) {
                catScore += score
            }
            if animalLabels.contains(result.identifier) {
                animalScore += score
            }
        }

        // 동물 합·개/고양이 중 큰 쪽이 기준 이하면 빼고, 아니면 개 품종 합과 고양이 합 중 큰 쪽
        let species: String? = animalScore <= minimumScore || max(dogScore, catScore) <= minimumScore
            ? nil : (dogScore >= catScore ? "dog" : "cat")

        let top = results.sorted { $0.confidence > $1.confidence }.prefix(3)
            .map { (Self.shortName($0.identifier), Double($0.confidence)) }
        return AnimalSpeciesResult(species: species, dogScore: dogScore, catScore: catScore, animalScore: animalScore, top: Array(top))
    }

    /// "tabby, tabby cat" → "tabby"
    private static func shortName(_ label: String) -> String {
        label.components(separatedBy: ",").first ?? label
    }
}
