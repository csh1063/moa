//
//  AlbumEntity+Cover.swift
//  Data
//
//  Created by sanghyeon on 10/15/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import SwiftData

/// 대표사진 규칙 — 모든 경로(사진 추가/삭제/제외, 클러스터링, 합치기/분리, 스플래시 동기화)가 이것만 쓴다.
/// 1) 사용자가 직접 고른 사진이 앨범에 남아 있으면 유지
/// 2) 인물/동물 앨범은 얼굴(동물) 화질이 가장 좋은 사진
/// 3) 그 외는 가장 최신 사진 — 영상이어도 된다(첫 프레임 썸네일로 표시됨)
extension AlbumEntity {

    /// 사진 구성이 늘거나 클러스터가 바뀐 뒤 호출 — 직접 고른 게 없으면 규칙대로 다시 고른다
    func refreshCover() {
        if coverPhotoManuallySet, containsPhoto(coverPhotoIdentifier) { return }
        coverPhotoManuallySet = false
        coverPhotoIdentifier = autoCoverIdentifier()
    }

    /// 사진을 더하기만 한 뒤 호출 — 앨범 전체를 읽지 않고 지금 대표와 새 사진만 비교한다(결과는 refreshCover와 같은 규칙)
    /// currentCover: 지금 대표사진이 이 앨범에 있으면 그 사진, 없으면 nil
    func refreshCoverAfterAdding(_ newPhotos: [PhotoEntity], currentCover: PhotoEntity?) {
        // 인물/동물은 화질 기준이라 클러스터 전체를 봐야 하고, 대표가 없거나 빠져 있으면 전체에서 다시 고른다
        guard from != "face", from != "animal", let currentCover else {
            refreshCover()
            return
        }
        if coverPhotoManuallySet { return }
        // 자동 대표는 가장 최신 사진이라, 새 사진 중 더 최신이 있을 때만 바뀐다
        if let newest = newPhotos.max(by: { $0.createdAt < $1.createdAt }), newest.createdAt > currentCover.createdAt {
            coverPhotoIdentifier = newest.localIdentifier
        }
    }

    /// 인물 앨범에 얼굴을 더하기만 한 뒤 호출 — 앨범 전체 얼굴을 읽지 않고 지금 대표 얼굴과 새 얼굴만 비교한다(결과는 refreshCover와 같은 규칙)
    /// newFaces: 앨범에 들어간 사진의 새 얼굴(제외한 사진 것은 빼고) / currentCover: coverPhotoInAlbum 결과
    func refreshCoverAfterAdding(faces newFaces: [FaceEmbeddingEntity], currentCover: PhotoEntity?) {
        guard let currentCover else {
            refreshCover()
            return
        }
        if coverPhotoManuallySet { return }
        // 대표 사진에 이 앨범 얼굴이 없으면(예전 규칙으로 정해진 대표) 전체에서 다시 고른다
        guard let currentQuality = currentCover.faceEmbeddings
            .filter({ $0.cluster?.album?.id == id }).map(\.captureQuality).max() else {
            refreshCover()
            return
        }
        if let best = newFaces.max(by: { $0.captureQuality < $1.captureQuality }),
           best.captureQuality > currentQuality, let photoId = best.photo?.localIdentifier {
            coverPhotoIdentifier = photoId
        }
    }

    /// 동물 앨범용 — 인물과 같은 방식, 기준은 탐지 신뢰도
    func refreshCoverAfterAdding(animals newAnimals: [AnimalEmbeddingEntity], currentCover: PhotoEntity?) {
        guard let currentCover else {
            refreshCover()
            return
        }
        if coverPhotoManuallySet { return }
        guard let currentConfidence = currentCover.animalEmbeddings
            .filter({ $0.cluster?.album?.id == id }).map(\.detectionConfidence).max() else {
            refreshCover()
            return
        }
        if let best = newAnimals.max(by: { $0.detectionConfidence < $1.detectionConfidence }),
           best.detectionConfidence > currentConfidence, let photoId = best.photo?.localIdentifier {
            coverPhotoIdentifier = photoId
        }
    }

    /// 지금 대표사진이 이 앨범에 들어 있으면 그 사진 — 앨범 전체 사진을 읽지 않고 대표 한 장만 확인한다
    func coverPhotoInAlbum(context: ModelContext) throws -> PhotoEntity? {
        guard let coverId = coverPhotoIdentifier else { return nil }
        let albumId = id
        var descriptor = FetchDescriptor<PhotoEntity>(predicate: #Predicate { $0.localIdentifier == coverId })
        descriptor.fetchLimit = 1
        guard let photo = try context.fetch(descriptor).first,
              photo.albums.contains(where: { $0.id == albumId }) else { return nil }
        return photo
    }

    /// 대표사진을 지우고 저장까지 끝낸 뒤 호출 — 타임라인·장소·컬렉션 등은 가장 최신 사진을 DB에 물어 앨범 전체(수천 장)를 읽지 않는다
    /// 저장 전에는 쓰지 말 것 — 저장 안 된 삭제가 있으면 1장만 가져오는 조회가 지운 사진을 가져왔다가 빼서 비어 버린다(12/25 Mac 확인)
    func replaceDeletedCover(context: ModelContext) throws {
        // 인물/동물은 화질 기준이라 묶음 전체에서 고른다
        guard from != "face", from != "animal" else {
            repairCoverIfMissing()
            return
        }
        coverPhotoManuallySet = false
        let albumId = id
        var descriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.albums.contains { $0.id == albumId } },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        coverPhotoIdentifier = try context.fetch(descriptor).first?.localIdentifier
    }

    /// 사진이 빠지거나 합쳐진 뒤 호출 — 지금 대표사진이 앨범에 남아 있으면(합칠 때 기준 앨범의 대표 포함) 그대로 둔다
    func repairCoverIfMissing() {
        if containsPhoto(coverPhotoIdentifier) { return }
        coverPhotoManuallySet = false
        coverPhotoIdentifier = autoCoverIdentifier()
    }

    private func containsPhoto(_ identifier: String?) -> Bool {
        guard let identifier else { return false }
        return photos.contains { $0.localIdentifier == identifier }
    }

    private func autoCoverIdentifier() -> String? {
        let photoIds = Set(photos.map { $0.localIdentifier })
        func inAlbum(_ photo: PhotoEntity?) -> Bool { photo.map { photoIds.contains($0.localIdentifier) } ?? false }

        switch from {
        case "face":
            if let best = clusters.flatMap({ $0.faceEmbeddings }).filter({ inAlbum($0.photo) })
                .max(by: { $0.captureQuality < $1.captureQuality }) {
                return best.photo?.localIdentifier
            }
        case "animal":
            if let best = animalClusters.flatMap({ $0.animalEmbeddings }).filter({ inAlbum($0.photo) })
                .max(by: { $0.detectionConfidence < $1.detectionConfidence }) {
                return best.photo?.localIdentifier
            }
        default:
            break
        }
        return photos.max(by: { $0.createdAt < $1.createdAt })?.localIdentifier
    }
}
