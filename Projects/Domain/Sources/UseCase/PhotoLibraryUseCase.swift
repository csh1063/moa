//
//  PhotoLibraryUseCase.swift
//  Domain
//
//  Created by sanghyeon on 3/12/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public protocol PhotoLibraryUseCase {
    /// 사진첩 전체 — 미분석 표시는 아직 안 채운 상태(unanalyzedIds로 나눠서 채운다)
    func fetchPhoto() async throws -> PhotoList
    /// 이 사진들 중 미분석으로 표시할 것 — 분석 기록 1만 장 넘게 한 번에 꺼내면 2초 걸려서(12/21) 화면에 보일 만큼씩 나눠 묻는다
    func unanalyzedIds(among photos: [PhotoInAlbum]) async throws -> Set<String>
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
        try await self.repository.fetchPhotos()
    }

    public func unanalyzedIds(among photos: [PhotoInAlbum]) async throws -> Set<String> {
        // 영상은 분석 대상이 아니라 미분석으로 표시하지 않는다
        let candidates = photos.filter { !$0.isVideo }.map(\.localIdentifier)
        let analyzed = Set(try dataRepository.fetchAnalyzed(among: candidates))
        return Set(candidates.filter { !analyzed.contains($0) })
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
