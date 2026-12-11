//
//  AnimalEmbedding.swift
//  Domain
//
//  Created by sanghyeon on 7/19/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import CoreGraphics

/// VNRecognizeAnimalsRequest가 구분하는 종 — Vision 프레임워크가 실제로 주는 라벨은 이 둘뿐이다.
public enum AnimalSpecies: String, Hashable, Codable {
    case dog
    case cat
}

public struct AnimalEmbedding: Hashable, ClusterableEmbedding {
    public let id: UUID
    public let embedding: [Float]
    public let boundingBox: CGRect
    public let species: AnimalSpecies
    public let photoId: String
    /// 대표 사진 고르는 점수(FastViT 개·고양이 점수 × √상자넓이) — 동물엔 화질 지표가 없어서 대신 쓴다, 이름은 예전(iOS 탐지 confidence) 그대로
    /// TODO: 다음에 DB 스키마를 크게 바꿀 때 coverScore로 이름 변경 — AnimalEmbeddingEntity와 같이
    public let detectionConfidence: Float

    public init(
        id: UUID = UUID(),
        embedding: [Float],
        boundingBox: CGRect,
        species: AnimalSpecies,
        photoId: String = "",
        detectionConfidence: Float = 0
    ) {
        self.id = id
        self.embedding = embedding
        self.boundingBox = boundingBox
        self.species = species
        self.photoId = photoId
        self.detectionConfidence = detectionConfidence
    }

    public static func == (lhs: AnimalEmbedding, rhs: AnimalEmbedding) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
