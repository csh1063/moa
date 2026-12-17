//
//  AlbumDetailUseCase.swift
//  Domain
//
//  Created by sanghyeon on 3/26/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public protocol AlbumDetailUseCase {
    /// 병합 등으로 기간/이름이 바뀌었을 수 있을 때 앨범 최신 상태를 다시 조회
    func fetchAlbum(id: UUID) async throws -> Album?
    func fetchPhotos(by albumId: UUID) async throws -> [Photo]
    func fetchPhotos(by albumId: UUID, offset: Int, limit: Int) async throws -> [Photo]
    /// 그리드 아이콘용 — 사진 id별 종류(영상·라이브·연사)를 사진 앱에 한 번에 묻는다
    func fetchMediaKinds(ids: [String]) async throws -> [String: PhotoMediaKind]
    func fetchPhotos(in albumId: UUID, alsoIn otherAlbumId: UUID) async throws -> [Photo]
    /// 인물·동물 앨범 대표 사진 속 그 얼굴(동물) 위치 — 여러 앨범을 한 번에
    func fetchCoverBoundingBoxes(albumIds: [UUID]) async throws -> [UUID: CGRect]
    func fetchFaceBoundingBoxes(albumId: UUID) async throws -> [String: CGRect]
    /// 대표 사진 후보 미리보기용 — fetchFaceBoundingBoxes와 같은 개념을 동물 앨범에 적용
    func fetchAnimalBoundingBoxes(albumId: UUID) async throws -> [String: CGRect]
    func editAlbumName(new name: String, id: UUID) async throws
    /// 사용자가 앨범 대표(커버) 사진을 직접 고른 경우 저장
    func updateCoverPhoto(id: UUID, identifier: String) async throws
    /// 앨범 삭제 — 인물/동물은 재분석해도 다시 안 생기게 블랙리스트까지 처리한다
    func deleteAlbum(_ album: Album) async throws
    func deletePhotos(_ photoIds: [String], albumId: UUID, deleteInLibrary: Bool) async throws
    func fetchOtherFaceAlbums(excluding albumId: UUID) async throws -> [AlbumMergeCandidate]
    func mergeAlbums(sourceId: UUID, targetId: UUID) async throws
    func excludePhoto(_ photoId: String, fromAlbumId: UUID) async throws
    func fetchClusters(albumId: UUID) async throws -> [FaceClusterSummary]
    func splitAlbum(albumId: UUID, clusterIds: [UUID]) async throws
    func fetchLinkedFaceAlbums(albumId: UUID) async throws -> [Album]

    // 동물 앨범용 — 이름/시그니처만 다를 뿐 얼굴 쪽과 동일한 동작(합치기/분리/제외/여행자 연결)
    func fetchOtherAnimalAlbums(excluding albumId: UUID) async throws -> [AlbumMergeCandidate]
    func mergeAnimalAlbums(sourceId: UUID, targetId: UUID) async throws
    func excludeAnimalPhoto(_ photoId: String, fromAlbumId: UUID) async throws
    func fetchAnimalClusters(albumId: UUID) async throws -> [FaceClusterSummary]
    func splitAnimalAlbum(albumId: UUID, clusterIds: [UUID]) async throws
    func fetchLinkedAnimalAlbums(albumId: UUID) async throws -> [Album]

    /// 여행자 관리 시트용 — 얼굴+동물 앨범을 연결된(여행자)/안 된(후보)으로 나눈다. "나"가 후보면 맨 앞
    func fetchTravelerManagementCandidates(albumId: UUID) async throws -> (travelers: [Album], others: [Album])
    /// 여행자 관리 시트의 "결정" — 얼굴/동물 id가 섞인 목록을 받아 각자의 연결 상태를 통째로 교체
    func updateLinkedTravelerAlbums(albumId: UUID, albumIds: [UUID]) async throws

    /// 여행 앨범 "사진 추가" 피커 — 기준 날짜 이전 사진(최신순) / 이후 사진(오래된순)
    func fetchLibraryPhotos(before date: Date, page: Int, pageCount: Int) async throws -> PhotoList
    func fetchLibraryPhotos(after date: Date, page: Int, pageCount: Int) async throws -> PhotoList
    /// 고른 사진들을 앨범에 추가 (아직 분석 안 된 사진이면 기본 정보로 새로 저장) + 등장 인물/동물 앨범 자동 연결
    func addPhotosToAlbum(albumId: UUID, photos: [PhotoInAlbum]) async throws
    /// 사진 삭제 후 호출 — 연결된 얼굴/동물 앨범 중 이 앨범에 더 이상 사진이 하나도 안 남은 건 연결 해제
    func pruneLinkedFaceAlbums(albumId: UUID) async throws
    func pruneLinkedAnimalAlbums(albumId: UUID) async throws

    /// 여행 앨범 병합 후보 — 기간이 가까운 다른 여행 앨범 순으로 정렬
    func fetchOtherTravelAlbums(excluding albumId: UUID) async throws -> [AlbumMergeCandidate]
    /// 여행 앨범 병합 — target을 source로 합치고 target은 삭제
    func mergeTravelAlbums(sourceId: UUID, targetId: UUID) async throws

    /// 분류순 보기용 — 전역 카테고리 앨범(자연/음식/공간 등) 조회
    func fetchAll(from: String) async throws -> [Album]
}

public final class DefaultAlbumDetailUseCase: AlbumDetailUseCase {

    private let repository: AlbumDataRepository
    private let libraryRepository: PhotoLibraryRepository
    private let faceClusterRepository: FaceClusterRepository
    private let animalClusterRepository: AnimalClusterRepository
    private let photoDataRepository: PhotoDataRepository
    private let travelRepository: TravelDetectionRepository

    public init(repository: AlbumDataRepository,
                libraryRepository: PhotoLibraryRepository,
                faceClusterRepository: FaceClusterRepository,
                animalClusterRepository: AnimalClusterRepository,
                photoDataRepository: PhotoDataRepository,
                travelRepository: TravelDetectionRepository) {
        self.repository = repository
        self.libraryRepository = libraryRepository
        self.faceClusterRepository = faceClusterRepository
        self.animalClusterRepository = animalClusterRepository
        self.photoDataRepository = photoDataRepository
        self.travelRepository = travelRepository
    }

    public func fetchAlbum(id: UUID) async throws -> Album? {
        try repository.fetchAlbum(id: id)
    }

    public func fetchPhotos(by albumId: UUID) async throws -> [Photo] {
        try repository.fetchPhotos(by: albumId)
    }

    public func fetchPhotos(by albumId: UUID, offset: Int, limit: Int) async throws -> [Photo] {
        try repository.fetchPhotos(by: albumId, offset: offset, limit: limit)
    }

    public func fetchPhotos(in albumId: UUID, alsoIn otherAlbumId: UUID) async throws -> [Photo] {
        try repository.fetchPhotos(in: albumId, alsoIn: otherAlbumId)
    }

    public func fetchCoverBoundingBoxes(albumIds: [UUID]) async throws -> [UUID: CGRect] {
        try repository.fetchCoverBoundingBoxes(albumIds: albumIds)
    }

    public func fetchFaceBoundingBoxes(albumId: UUID) async throws -> [String: CGRect] {
        try repository.fetchFaceBoundingBoxes(albumId: albumId)
    }

    public func fetchAnimalBoundingBoxes(albumId: UUID) async throws -> [String: CGRect] {
        try repository.fetchAnimalBoundingBoxes(albumId: albumId)
    }

    public func editAlbumName(new name: String, id: UUID) async throws {
        try repository.updateAlbumName(new: name, id: id)
    }

    public func updateCoverPhoto(id: UUID, identifier: String) async throws {
        try repository.updateCoverPhoto(id: id, identifier: identifier)
    }

    public func deleteAlbum(_ album: Album) async throws {
        switch album.from {
        case "face":
            try await faceClusterRepository.deleteAlbum(albumId: album.id)
            try repository.syncAlbums()
        case "animal":
            try await animalClusterRepository.deleteAlbum(albumId: album.id)
            try repository.syncAlbums()
        default:
            try repository.delete(id: album.id)
        }
    }

    public func fetchMediaKinds(ids: [String]) async throws -> [String: PhotoMediaKind] {
        try await libraryRepository.fetchMediaKinds(ids: ids)
    }

    public func deletePhotos(_ photoIds: [String], albumId: UUID, deleteInLibrary: Bool) async throws {
        if deleteInLibrary {
            try await libraryRepository.deletePhotos(by: photoIds)
            // 라이브러리에서 지웠으면 사진 기록 자체를 지워서 이 사진이 든 모든 앨범의 개수/커버를 같이 정리
            try photoDataRepository.deleteBatch(identifiers: photoIds)
        } else {
            try repository.deletePhotos(albumId: albumId, photoIdentifiers: photoIds)
        }
        // 메인 앨범 목록의 장수·대표도 바로 바뀌게
        try repository.syncAlbums()
    }

    public func fetchOtherFaceAlbums(excluding albumId: UUID) async throws -> [AlbumMergeCandidate] {
        try await faceClusterRepository.fetchOtherFaceAlbumsSortedBySimilarity(excluding: albumId)
    }

    public func mergeAlbums(sourceId: UUID, targetId: UUID) async throws {
        try await faceClusterRepository.mergeAlbums(sourceId: sourceId, targetId: targetId)
        try repository.syncAlbums()
    }

    public func excludePhoto(_ photoId: String, fromAlbumId: UUID) async throws {
        try await faceClusterRepository.excludePhoto(photoId: photoId, fromAlbumId: fromAlbumId)
        try repository.syncAlbums()
    }

    public func fetchClusters(albumId: UUID) async throws -> [FaceClusterSummary] {
        try await faceClusterRepository.fetchClusters(albumId: albumId)
    }

    public func splitAlbum(albumId: UUID, clusterIds: [UUID]) async throws {
        try await faceClusterRepository.splitAlbum(albumId: albumId, clusterIds: clusterIds)
        try repository.syncAlbums()
    }

    public func fetchLinkedFaceAlbums(albumId: UUID) async throws -> [Album] {
        try repository.fetchLinkedFaceAlbums(albumId: albumId)
    }

    // MARK: - 동물 앨범 (얼굴과 동일한 동작, 대상 repository만 다름)

    public func fetchOtherAnimalAlbums(excluding albumId: UUID) async throws -> [AlbumMergeCandidate] {
        try await animalClusterRepository.fetchOtherAnimalAlbumsSortedBySimilarity(excluding: albumId)
    }

    public func mergeAnimalAlbums(sourceId: UUID, targetId: UUID) async throws {
        try await animalClusterRepository.mergeAlbums(sourceId: sourceId, targetId: targetId)
        try repository.syncAlbums()
    }

    public func excludeAnimalPhoto(_ photoId: String, fromAlbumId: UUID) async throws {
        try await animalClusterRepository.excludePhoto(photoId: photoId, fromAlbumId: fromAlbumId)
        try repository.syncAlbums()
    }

    public func fetchAnimalClusters(albumId: UUID) async throws -> [FaceClusterSummary] {
        try await animalClusterRepository.fetchClusters(albumId: albumId)
    }

    public func splitAnimalAlbum(albumId: UUID, clusterIds: [UUID]) async throws {
        try await animalClusterRepository.splitAlbum(albumId: albumId, clusterIds: clusterIds)
        try repository.syncAlbums()
    }

    public func fetchLinkedAnimalAlbums(albumId: UUID) async throws -> [Album] {
        try repository.fetchLinkedAnimalAlbums(albumId: albumId)
    }

    // MARK: - 여행자 관리 (얼굴 + 동물 통합)

    public func fetchTravelerManagementCandidates(albumId: UUID) async throws -> (travelers: [Album], others: [Album]) {
        let allFaceAlbums = try repository.fetchAll(from: "face")
        let allAnimalAlbums = try repository.fetchAll(from: "animal")
        let linkedFaceIds = Set(try repository.fetchLinkedFaceAlbums(albumId: albumId).map { $0.id })
        let linkedAnimalIds = Set(try repository.fetchLinkedAnimalAlbums(albumId: albumId).map { $0.id })

        let faceTravelers = allFaceAlbums.filter { linkedFaceIds.contains($0.id) }
        let animalTravelers = allAnimalAlbums.filter { linkedAnimalIds.contains($0.id) }

        var faceOthers = allFaceAlbums.filter { !linkedFaceIds.contains($0.id) }
        let animalOthers = allAnimalAlbums.filter { !linkedAnimalIds.contains($0.id) }
        if let meIndex = faceOthers.firstIndex(where: { $0.displayName == "나" }) {
            let me = faceOthers.remove(at: meIndex)
            faceOthers.insert(me, at: 0)
        }

        return (faceTravelers + animalTravelers, faceOthers + animalOthers)
    }

    public func updateLinkedTravelerAlbums(albumId: UUID, albumIds: [UUID]) async throws {
        let allFaceIds = Set(try repository.fetchAll(from: "face").map { $0.id })
        let allAnimalIds = Set(try repository.fetchAll(from: "animal").map { $0.id })
        let selected = Set(albumIds)

        try repository.updateLinkedFaceAlbums(albumId: albumId, faceAlbumIds: Array(selected.intersection(allFaceIds)))
        try repository.updateLinkedAnimalAlbums(albumId: albumId, animalAlbumIds: Array(selected.intersection(allAnimalIds)))
    }

    public func fetchLibraryPhotos(before date: Date, page: Int, pageCount: Int) async throws -> PhotoList {
        try await libraryRepository.fetchPhotos(before: date, page: page, pageCount: pageCount)
    }

    public func fetchLibraryPhotos(after date: Date, page: Int, pageCount: Int) async throws -> PhotoList {
        try await libraryRepository.fetchPhotos(after: date, page: page, pageCount: pageCount)
    }

    public func addPhotosToAlbum(albumId: UUID, photos: [PhotoInAlbum]) async throws {
        guard !photos.isEmpty else { return }

        // 아직 분석 안 된 사진은 기본 정보로라도 먼저 저장해야 앨범에 연결된다
        for photo in photos {
            let basicPhoto = Photo(
                localIdentifier: photo.localIdentifier,
                createdAt: photo.createdDate ?? Date(),
                latitude: photo.latitude,
                longitude: photo.longitude
            )
            try photoDataRepository.savePhoto(photo: basicPhoto)
        }

        let photoIds = photos.map { $0.localIdentifier }
        try repository.addPhotos(albumId: albumId, photoIdentifiers: photoIds)

        // 새로 추가된 사진에 등장하는 얼굴/동물이 있으면 그 앨범들도 여행자로 자동 연결
        let newFaceAlbumIds = try await faceClusterRepository.fetchFaceAlbumIds(forPhotoIds: photoIds)
        if !newFaceAlbumIds.isEmpty {
            let currentLinkedIds = try repository.fetchLinkedFaceAlbums(albumId: albumId).map { $0.id }
            let union = Array(Set(currentLinkedIds).union(newFaceAlbumIds))
            try repository.updateLinkedFaceAlbums(albumId: albumId, faceAlbumIds: union)
        }

        let newAnimalAlbumIds = try await animalClusterRepository.fetchAnimalAlbumIds(forPhotoIds: photoIds)
        if !newAnimalAlbumIds.isEmpty {
            let currentLinkedIds = try repository.fetchLinkedAnimalAlbums(albumId: albumId).map { $0.id }
            let union = Array(Set(currentLinkedIds).union(newAnimalAlbumIds))
            try repository.updateLinkedAnimalAlbums(albumId: albumId, animalAlbumIds: union)
        }

        try repository.syncAlbums()
    }

    public func pruneLinkedFaceAlbums(albumId: UUID) async throws {
        let linkedFaceAlbums = try repository.fetchLinkedFaceAlbums(albumId: albumId)
        let photoIdsByAlbum = try repository.fetchPhotoIdentifiersByAlbum(ids: [albumId] + linkedFaceAlbums.map(\.id))
        let remainingPhotoIds = photoIdsByAlbum[albumId] ?? []
        let candidates: [(id: UUID, photoIds: Set<String>)] = linkedFaceAlbums.map { ($0.id, photoIdsByAlbum[$0.id] ?? []) }
        let keptIds = TravelerLinking.linkedAlbumIds(tripPhotoIds: remainingPhotoIds, candidates: candidates)
        try repository.updateLinkedFaceAlbums(albumId: albumId, faceAlbumIds: keptIds)
    }

    public func pruneLinkedAnimalAlbums(albumId: UUID) async throws {
        let linkedAnimalAlbums = try repository.fetchLinkedAnimalAlbums(albumId: albumId)
        let photoIdsByAlbum = try repository.fetchPhotoIdentifiersByAlbum(ids: [albumId] + linkedAnimalAlbums.map(\.id))
        let remainingPhotoIds = photoIdsByAlbum[albumId] ?? []
        let candidates: [(id: UUID, photoIds: Set<String>)] = linkedAnimalAlbums.map { ($0.id, photoIdsByAlbum[$0.id] ?? []) }
        let keptIds = TravelerLinking.linkedAlbumIds(tripPhotoIds: remainingPhotoIds, candidates: candidates)
        try repository.updateLinkedAnimalAlbums(albumId: albumId, animalAlbumIds: keptIds)
    }

    public func fetchOtherTravelAlbums(excluding albumId: UUID) async throws -> [AlbumMergeCandidate] {
        try repository.fetchOtherTravelAlbums(excluding: albumId)
    }

    /// source(보고 있는 앨범)를 남기고 target을 지운다 — 두 기간 사이 사진을 전부 다시 모으고 동행자를 다시 계산, 이름은 source 유지
    public func mergeTravelAlbums(sourceId: UUID, targetId: UUID) async throws {
        let travelAlbums = try repository.fetchAll(from: "travel")
        guard let source = travelAlbums.first(where: { $0.id == sourceId }),
              let target = travelAlbums.first(where: { $0.id == targetId }) else { return }

        let starts = [source.startDate, target.startDate].compactMap { $0 }
        let ends = [source.endDate, target.endDate].compactMap { $0 }
        guard let mergedStart = starts.min(), let mergedEnd = ends.max() else { return }

        let photoIdentifiers = try photoDataRepository.fetchPhotoIdentifiers(from: mergedStart, to: mergedEnd)

        // 이름은 기준 앨범(이 앨범의 메뉴에서 합치기를 누른 쪽) 그대로 — 바치님 확정 규칙
        let displayName = source.displayName

        // 연결된 얼굴/동물 앨범도 기존 것들의 합집합이 아니라, 새로 모인 전체 사진 기준으로 다시 계산
        let mergedPhotoIdSet = Set(photoIdentifiers)

        // 후보 순서는 fetchAll 순서(사진 많은 순) 그대로, 사진 id는 종류마다 한 번에 읽는다
        let facePhotoIdsByAlbum = try repository.fetchPhotoIdentifiersByAlbum(from: "face")
        let faceCandidates: [(id: UUID, photoIds: Set<String>)] = try repository.fetchAll(from: "face")
            .map { ($0.id, facePhotoIdsByAlbum[$0.id] ?? []) }
        let linkedFaceAlbumIds = TravelerLinking.linkedAlbumIds(tripPhotoIds: mergedPhotoIdSet, candidates: faceCandidates)

        let animalPhotoIdsByAlbum = try repository.fetchPhotoIdentifiersByAlbum(from: "animal")
        let animalCandidates: [(id: UUID, photoIds: Set<String>)] = try repository.fetchAll(from: "animal")
            .map { ($0.id, animalPhotoIdsByAlbum[$0.id] ?? []) }
        let linkedAnimalAlbumIds = TravelerLinking.linkedAlbumIds(tripPhotoIds: mergedPhotoIdSet, candidates: animalCandidates)

        try repository.mergeTravelAlbums(
            sourceId: sourceId,
            targetId: targetId,
            photoIdentifiers: photoIdentifiers,
            startDate: mergedStart,
            endDate: mergedEnd,
            displayName: displayName,
            linkedFaceAlbumIds: linkedFaceAlbumIds,
            linkedAnimalAlbumIds: linkedAnimalAlbumIds
        )
        try repository.syncAlbums()
    }

    public func fetchAll(from: String) async throws -> [Album] {
        try repository.fetchAll(from: from)
    }
}
