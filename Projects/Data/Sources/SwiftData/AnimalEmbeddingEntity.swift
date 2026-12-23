//
//  AnimalEmbeddingEntity.swift
//  Data
//
//  Created by sanghyeon on 7/19/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import SwiftData
import Foundation

@Model
public final class AnimalEmbeddingEntity {
    @Attribute(.unique) public var id: UUID
    public var embeddingData: Data
    public var boundingBoxX: Double
    public var boundingBoxY: Double
    public var boundingBoxWidth: Double
    public var boundingBoxHeight: Double
    public var species: String
    /// 대표 사진 고르는 점수(FastViT 개·고양이 점수 × √상자넓이) — 예전엔 iOS 탐지 confidence였고, DB 구조를 안 바꾸려고 이름만 그대로 둔다
    /// TODO: 다음에 DB 스키마를 크게 바꿀 때 coverScore로 이름 변경(마이그레이션 포함) — 도메인 AnimalEmbedding도 같이
    public var detectionConfidence: Double = 0

    public var photo: PhotoEntity?

    @Relationship(deleteRule: .nullify)
    public var cluster: AnimalClusterEntity?

    public init(
        id: UUID = UUID(),
        embeddingData: Data,
        boundingBoxX: Double,
        boundingBoxY: Double,
        boundingBoxWidth: Double,
        boundingBoxHeight: Double,
        species: String,
        detectionConfidence: Double = 0,
        photo: PhotoEntity? = nil,
        cluster: AnimalClusterEntity? = nil
    ) {
        self.id = id
        self.embeddingData = embeddingData
        self.boundingBoxX = boundingBoxX
        self.boundingBoxY = boundingBoxY
        self.boundingBoxWidth = boundingBoxWidth
        self.boundingBoxHeight = boundingBoxHeight
        self.species = species
        self.detectionConfidence = detectionConfidence
        self.photo = photo
        self.cluster = cluster
    }
}
