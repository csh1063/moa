//
//  SimilarPhotoClusterRepository.swift
//  Domain
//
//  Created by sanghyeon on 6/24/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

public protocol SimilarPhotoClusterRepository {
    /// 새 사진의 시간 윈도우 안 사진만 비교해서 기존 앨범에 더하거나 새로 만든다(기존 앨범은 안 지우고, 두 앨범이 이어지면 합침)
    /// 재생성도 앨범을 지운 뒤 전체 사진을 새 사진으로 넘겨 같은 함수를 쓴다
    /// 윈도우 안 이웃 사진은 저장소가 직접 그 구간만 읽는다
    func clusterNewPhotos(
        newPhotos: [Photo],
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws
}
