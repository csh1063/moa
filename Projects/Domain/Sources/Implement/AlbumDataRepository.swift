//
//  AlbumDataRepository.swift
//  Domain
//
//  Created by sanghyeon on 3/21/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Combine

public protocol AlbumDataRepository {

    var albumsPublisher: AnyPublisher<[Album], Never> {get}

    func saveAlbum(album: Album, returnExist: Bool) throws -> Album?
    func fetchAll() throws -> [Album]
    func fetchAll(from: String) throws -> [Album]
    /// 병합 등으로 앨범 상세를 열어둔 채로 서버 쪽 상태(기간/이름 등)가 바뀌었을 수 있을 때, 최신 상태로 다시 조회
    func fetchAlbum(id: UUID) throws -> Album?
    func fetchPhotos(by albumId: UUID) throws -> [Photo]
    /// 이 종류 앨범마다 사진 id — id만 필요할 때(여행자 연결) 사진을 앨범마다 따로 읽지 않고 한 번에
    func fetchPhotoIdentifiersByAlbum(from: String) throws -> [UUID: Set<String>]
    /// 주어진 앨범들의 사진 id — 위와 같고 앨범을 id로 고른다
    func fetchPhotoIdentifiersByAlbum(ids: [UUID]) throws -> [UUID: Set<String>]
    /// 앨범 사진을 최신순으로 한 페이지씩
    func fetchPhotos(by albumId: UUID, offset: Int, limit: Int) throws -> [Photo]
    /// 앨범 사진 전체(최신순)와 사진마다 속한 앨범 id — 다른 앨범과의 교집합을 그 앨범 전체를 읽지 않고 구할 때
    func fetchPhotosWithMemberships(albumId: UUID) throws -> (photos: [Photo], memberships: [String: Set<UUID>])
    func fetchFaceBoundingBoxes(albumId: UUID) throws -> [String: CGRect]
    /// 대표 사진 후보 미리보기용 — fetchFaceBoundingBoxes와 같은 개념을 동물 앨범에 적용
    func fetchAnimalBoundingBoxes(albumId: UUID) throws -> [String: CGRect]
    /// 앨범 커버 사진 안의 얼굴/동물 위치 — 셀 목록을 만들 때 여러 앨범을 한 번에 조회한다(위치 못 찾은 앨범은 빠짐)
    func fetchCoverBoundingBoxes(albumIds: [UUID]) throws -> [UUID: CGRect]
    func updateAlbum(album: Album) throws
    func updateAlbumName(new name: String, id: UUID) throws
    /// 사용자가 앨범 대표(커버) 사진을 직접 고른 경우 저장
    func updateCoverPhoto(id: UUID, identifier: String) throws
    func delete(id: UUID) throws
    func deleteAutoAlbums(by from: String, onProgress: (Double) -> Void) throws  // 자동 앨범만 삭제
    func addPhotos(albumId: UUID, photoIdentifiers: [String]) throws
    func deletePhotos(albumId: UUID, photoIdentifiers: [String]) throws
    func syncAlbums() throws
    func deleteAll(onProgress: (Double) -> Void) throws
    func dataStoreSize() -> Int64
    func pruneOldHistory()

    /// 여행 앨범 생성 시점에 사진이 겹치는 얼굴 앨범들을 연결
    func updateLinkedFaceAlbums(albumId: UUID, faceAlbumIds: [UUID]) throws
    /// 연결된 얼굴 앨범들을 현재 상태(이름 변경 여부 포함) 그대로 조회
    func fetchLinkedFaceAlbums(albumId: UUID) throws -> [Album]

    /// updateLinkedFaceAlbums/fetchLinkedFaceAlbums와 같은 개념을 동물 앨범에 적용
    func updateLinkedAnimalAlbums(albumId: UUID, animalAlbumIds: [UUID]) throws
    func fetchLinkedAnimalAlbums(albumId: UUID) throws -> [Album]

    /// 여행 합치기 후보 — 현재 앨범과 기간이 가까운 순
    func fetchOtherTravelAlbums(excluding albumId: UUID) throws -> [AlbumMergeCandidate]
    /// 여행 합치기 — source를 계산된 값(사진/기간/이름/동행자)으로 갱신하고 target은 삭제
    func mergeTravelAlbums(
        sourceId: UUID,
        targetId: UUID,
        photoIdentifiers: [String],
        startDate: Date,
        endDate: Date,
        displayName: String,
        linkedFaceAlbumIds: [UUID],
        linkedAnimalAlbumIds: [UUID]
    ) throws
}

extension AlbumDataRepository {
    func saveAlbum(album: Album, returnExist: Bool = false) throws -> Album? {
        try self.saveAlbum(album: album, returnExist: returnExist)
    }

    func deleteAutoAlbums(by from: String = "all") throws {
        try self.deleteAutoAlbums(by: from, onProgress: { _ in })
    }
}
