//
//  MyPageUseCase.swift
//  Domain
//
//  Created by sanghyeon on 4/30/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public protocol MyPageUseCase {
    func photoCount() async throws -> Int
    func lastAnalyzeDate() async throws -> String
    func photoUnanalysisCount() async throws -> Int
    /// 미분석 사진 수와 같은 기준의 사진들 — 왜 분석이 안 됐는지 직접 보는 테스트용
    func unanalyzedPhotos() async throws -> [Photo]
    func checkPermission() async throws -> PhotoPermission
    func getDisplayMode() async throws -> String
    func changeDisplayMode(_ mode: String) async throws
    func nextDisplayMode() async throws -> String
    func analysisDataSize() async throws -> Int64
}

public final class DefaultMyPageUseCase: MyPageUseCase {

    private let photoLibraryRepository: PhotoLibraryRepository
    private let photoDataRepository: PhotoDataRepository
    private let userDefaultRepository: UserDefaultRepository
    private let albumDataRepository: AlbumDataRepository

    public init(photoLibraryRepository: PhotoLibraryRepository,
                photoDataRepository: PhotoDataRepository,
                userDefaultRepository: UserDefaultRepository,
                albumDataRepository: AlbumDataRepository) {
        self.photoLibraryRepository = photoLibraryRepository
        self.photoDataRepository = photoDataRepository
        self.userDefaultRepository = userDefaultRepository
        self.albumDataRepository = albumDataRepository
    }

    public func photoCount() async throws -> Int {
        try photoDataRepository.fetchPhotoCount()
    }

    public func analysisDataSize() async throws -> Int64 {
        albumDataRepository.dataStoreSize()
    }

    public func lastAnalyzeDate() async throws -> String {
        try await userDefaultRepository.fetchAnalyzedDate()
    }

    public func photoUnanalysisCount() async throws -> Int {
        // 영상은 분석 대상이 아니라 세면 분석해도 안 줄어든다 — 분석 시작 안내와 같은 기준
        let photoIds = try await self.photoLibraryRepository.fetchImageIds()
        return photoIds.count - (try photoDataRepository.fetchAnalyzedCount(among: photoIds))
    }

    public func unanalyzedPhotos() async throws -> [Photo] {
        // 미분석 사진 수와 같은 기준(영상 제외, 라벨 분석 완료 표시 없음) — 아직 DB에 없는 새 사진도 보이게 사진 앱 목록에서 만든다
        let analyzedIds = Set(try photoDataRepository.fetchAnalyzed())
        return try await photoLibraryRepository.fetchPhotos().photos
            .filter { !$0.isVideo && !analyzedIds.contains($0.localIdentifier) }
            .map { Photo(localIdentifier: $0.localIdentifier, createdAt: $0.createdDate ?? Date(),
                         latitude: $0.latitude, longitude: $0.longitude) }
    }

    public func checkPermission() async throws -> PhotoPermission {
        try await photoLibraryRepository.checkPermission()
    }

    public func getDisplayMode() async throws -> String {
        try await userDefaultRepository.fetchDisplayMode()
    }

    public func changeDisplayMode(_ mode: String) async throws {
        try await userDefaultRepository.saveDisplayMode(mode)
    }

    public func nextDisplayMode() async throws -> String {
        let now = try await userDefaultRepository.fetchDisplayMode()

        switch now {
        case "light":
            try await userDefaultRepository.saveDisplayMode("dark")
            return "dark"
        case "dark":
            try await userDefaultRepository.saveDisplayMode("")
            return ""
        default:
            try await userDefaultRepository.saveDisplayMode("light")
            return "light"
        }
    }
}
