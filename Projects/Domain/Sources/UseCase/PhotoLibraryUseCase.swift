//
//  PhotoLibraryUseCase.swift
//  Domain
//
//  Created by sanghyeon on 3/12/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public protocol PhotoLibraryUseCase {
    func fetchPhoto() async throws -> PhotoList
    func checkPermission() async throws -> PhotoPermission
    /// 사진 앱에서 지우고(시스템 확인창) 모아 기록도 지운다 — 기록을 지워야 그 사진이 든 모든 앨범의 개수·대표가 같이 정리된다
    func deletePhotos(ids: [String]) async throws
}

public class DefaultPhotoLibraryUseCase: PhotoLibraryUseCase {

    private let repository: PhotoLibraryRepository
    private let dataRepository: PhotoDataRepository
    private let albumDataRepository: AlbumDataRepository

    public init(repository: PhotoLibraryRepository, dataRepository: PhotoDataRepository, albumDataRepository: AlbumDataRepository) {
        self.repository = repository
        self.dataRepository = dataRepository
        self.albumDataRepository = albumDataRepository
    }

    public func fetchPhoto() async throws -> PhotoList {

        let library = try await self.repository.fetchPhotos()

        // 미분석 표시에는 id만 있으면 된다 — 위치 같은 사진 정보는 뷰어가 보고 있는 사진 것만 따로 불러온다
        let analyzedIds = Set(try dataRepository.fetchAnalyzed())

        let updatedPhotos = library.photos.map { libraryPhoto -> PhotoInAlbum in
            var updatedPhoto = libraryPhoto
            // 영상은 분석 대상이 아니라 미분석으로 표시하지 않는다
            updatedPhoto.isUnanalysis = !libraryPhoto.isVideo && !analyzedIds.contains(libraryPhoto.localIdentifier)
            return updatedPhoto
        }

        return PhotoList(
            title: library.title,
            photos: updatedPhotos,
            hasNext: library.hasNext,
            totalCount: library.totalCount
        )
    }

    public func checkPermission() async throws -> PhotoPermission {
        try await self.repository.checkPermission()
    }

    public func deletePhotos(ids: [String]) async throws {
        // 사진 앱 확인창에서 취소하면 여기서 에러로 빠져서 모아 기록은 그대로 남는다
        try await repository.deletePhotos(by: ids)
        try dataRepository.deleteBatch(identifiers: ids)
        // 메인 앨범 목록의 장수·대표도 바로 바뀌게
        try albumDataRepository.syncAlbums()
    }
}
