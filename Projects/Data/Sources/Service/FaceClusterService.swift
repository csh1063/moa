//
//  FaceClusterService.swift
//  Data
//
//  Created by sanghyeon on 5/18/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Domain
import Foundation
import UIKit

// MARK: - FaceClusterService

/// ClusteringEngine을 사람 얼굴(AdaFace_IR50, 512차원) 기준값으로 감싼 래퍼
public final class FaceClusterService {

    private let engine = ClusteringEngine<FaceEmbedding>(config: .faceDefault, logTag: "FaceClusterService")
    /// 새 얼굴을 기존 인물 묶음 대표값에 붙일 때 기준 — 묶을 때 쓰는 유사도와 같은 값
    public static let similarityThreshold = ClusteringConfig.faceDefault.similarityThreshold

    private let libraryService: PhotoLibraryService

    public init(libraryService: PhotoLibraryService) {
        self.libraryService = libraryService
    }

    private var debugSaveCount = 0

    private func save(id: String, boundingBox: CGRect) async throws {
        if let image = try await loadImage(photoId: id) {
            self.saveDebugCrop(image, boundingBox: boundingBox)
        }
    }

    private func saveDebugCrop(_ image: CGImage, boundingBox: CGRect) {
        guard debugSaveCount < 20 else { return }
        guard let cropped = cropFace(from: image, boundingBox: boundingBox) else { return }
        let uiImage = UIImage(cgImage: cropped)
        UIImageWriteToSavedPhotosAlbum(uiImage, nil, nil, nil)
        debugSaveCount += 1
    }

    private func cropFace(from image: CGImage, boundingBox: CGRect) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)

        let scale: CGFloat = 1.1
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

    private func loadImage(photoId: String, size: CGFloat = 1024) async throws -> CGImage? {
        try await libraryService.loadImage(
            id: photoId,
            type: .specialSize(CGSize(width: size, height: size))
        )
    }

    // MARK: - Public

    public func cluster(embeddings: [FaceEmbedding]) -> [ClusterResult<FaceEmbedding>] {
        engine.cluster(embeddings: embeddings)
    }

    /// 이 화질 이상인 얼굴을 "좋은 얼굴"로 본다
    private static let goodQuality: Float = 0.4
    /// 좋은 얼굴이 이만큼 있는 묶음만 인물이 된다 — 낮은 화질 얼굴(손·감은 눈·가린 얼굴)끼리 서로 비슷해서 엉뚱한 인물이 생겼다(12/16 인물 30).
    /// 묶을 때는 낮은 화질 얼굴도 같이 넣는다 — 같은 사람의 안경 쓴 얼굴과 안 쓴 얼굴을 이어 주는 역할을 한다(좋은 얼굴만 묶었더니 갈라졌다, 12/18).
    /// 버려지는 묶음엔 진짜 인물도 있지만 서로 유사도부터 낮아서 같이 버리기로 함(12/18 실기기 확인)
    private static let minimumGoodFaces = 2

    public func clusterWithLeftoverRetry(
        embeddings: [FaceEmbedding],
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) -> ClusteringOutcome<FaceEmbedding> {
        let outcome = engine.clusterWithLeftoverRetry(embeddings: embeddings, maxRetryRounds: 3, onProgress: onProgress)
        var clusters: [ClusterResult<FaceEmbedding>] = []
        var leftover = outcome.leftover
        for cluster in outcome.clusters {
            let goodFaces = cluster.embeddings.filter { $0.captureQuality >= Self.goodQuality }.count
            guard goodFaces >= Self.minimumGoodFaces else {
                debugLog("⛔️ [FaceClusterService] 좋은 얼굴 \(goodFaces)개뿐인 묶음 버림 (\(cluster.embeddings.count)장)")
                leftover.append(contentsOf: cluster.embeddings)
                continue
            }
            clusters.append(cluster)
        }
        return ClusteringOutcome(clusters: clusters, leftover: leftover)
    }
}
