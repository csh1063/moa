//
//  PhotoImageUseCase.swift
//  Domain
//
//  Created by sanghyeon on 4/25/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public protocol PhotoImageUseCase {
    func loadImage<T>(id: String, type: LoadPhotoOptionType) async throws -> ImageData<T>
    /// 그리드/카드 썸네일 전용 저화질→고화질 순차 로딩
    func loadImageProgressive<T>(id: String, size: CGSize, onImage: @escaping (ImageData<T>, _ isFinal: Bool) -> Void) async
    /// 한 화면에 한꺼번에 뜰 사진들의 정보를 한 번에 미리 읽어 둔다
    func preloadAssets(ids: [String]) async
}

public class DefaultPhotoImageUseCase: PhotoImageUseCase {

    private let repository: PhotoLibraryRepository

    public init(repository: PhotoLibraryRepository) {
        self.repository = repository
    }

    public func loadImage<T>(id: String, type: LoadPhotoOptionType) async throws -> ImageData<T> {
        return try await self.repository.loadImage(id: id, type: type)
    }

    public func loadImageProgressive<T>(id: String, size: CGSize, onImage: @escaping (ImageData<T>, Bool) -> Void) async {
        await self.repository.loadImageProgressive(id: id, size: size, onImage: onImage)
    }

    public func preloadAssets(ids: [String]) async {
        await self.repository.preloadAssets(ids: ids)
    }
}
