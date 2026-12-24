//
//  DefaultPhotoDataRepository.swift
//  Data
//
//  Created by sanghyeon on 3/21/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import SwiftData
import Foundation
import Domain

public final class DefaultPhotoDataRepository: PhotoDataRepository {

    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    public func savePhoto(photo: Photo) throws {
        try ModelWriter.write(container) { context in
            let identifier = photo.localIdentifier
            let fetchDescriptor = FetchDescriptor<PhotoEntity>(
                predicate: #Predicate { $0.localIdentifier == identifier }
            )

            let existing = try context.fetch(fetchDescriptor)
            guard existing.isEmpty else { return }

            let entity = PhotoEntity(
                id: photo.id,
                localIdentifier: photo.localIdentifier,
                createdAt: photo.createdAt,
                latitude: photo.latitude,
                longitude: photo.longitude,
                isoCountryCode: photo.isoCountryCode,
                address: photo.address,
                addressEn: photo.addressEn,
                year: photo.year,
                month: photo.month,
                isVideo: photo.isVideo
            )
            context.insert(entity)
            try context.save()
        }
    }

    // 기존 id를 한 번에 조회하고 하나의 context에 모아 넣은 뒤 일정 개수마다 저장한다
    public func saveAllPhotosBase(_ photos: [Photo]) throws {
        try ModelWriter.write(container) { context in
            guard !photos.isEmpty else { return }

            var idDescriptor = FetchDescriptor<PhotoEntity>()
            idDescriptor.propertiesToFetch = [\.localIdentifier]
            let existingIds = Set(try context.fetch(idDescriptor).map { $0.localIdentifier })

            let batchSize = 500
            var pendingCount = 0

            for photo in photos where !existingIds.contains(photo.localIdentifier) {
                let entity = PhotoEntity(
                    id: photo.id,
                    localIdentifier: photo.localIdentifier,
                    createdAt: photo.createdAt,
                    latitude: photo.latitude,
                    longitude: photo.longitude,
                    isoCountryCode: photo.isoCountryCode,
                    address: photo.address,
                    addressEn: photo.addressEn,
                    year: photo.year,
                    month: photo.month,
                    isVideo: photo.isVideo
                )
                context.insert(entity)
                pendingCount += 1

                if pendingCount >= batchSize {
                    try context.save()
                    pendingCount = 0
                }
            }

            if pendingCount > 0 {
                try context.save()
            }
        }
    }

    /// 분석 결과 저장 — 사진이 없으면 만들고 들어온 값만 갱신, 라벨/얼굴/동물 임베딩은 새 값이 있을 때만 통째로 교체
    public func saveAndUpdateLabels(photo: Photo, labels: [PhotoLabel], marksAnalyzed: Bool) async throws {
        try await Task.detached(priority: .high) { [container] in
            try ModelWriter.write(container) { context in
                let identifier = photo.localIdentifier
                let fetchDescriptor = FetchDescriptor<PhotoEntity>(
                    predicate: #Predicate { $0.localIdentifier == identifier }
                )

                let entity: PhotoEntity
                if let existing = try context.fetch(fetchDescriptor).first {
                    entity = existing

                    if let latitude = photo.latitude { entity.latitude = latitude }
                    if let longitude = photo.longitude { entity.longitude = longitude }
                    if let isoCountryCode = photo.isoCountryCode { entity.isoCountryCode = isoCountryCode }
                    if let address = photo.address { entity.address = address }
                    if let addressEn = photo.addressEn { entity.addressEn = addressEn }
                    if let year = photo.year { entity.year = year }
                    if let month = photo.month { entity.month = month }
                } else {
                    entity = PhotoEntity(
                        id: photo.id,
                        localIdentifier: photo.localIdentifier,
                        createdAt: photo.createdAt,
                        latitude: photo.latitude,
                        longitude: photo.longitude,
                        isoCountryCode: photo.isoCountryCode,
                        address: photo.address,
                        addressEn: photo.addressEn,
                        year: photo.year,
                        month: photo.month,
                        isVideo: photo.isVideo
                    )
                    context.insert(entity)
                }

                if !labels.isEmpty {
                    entity.labels.forEach { context.delete($0) }

                    labels.forEach {
                        let labelEntity = PhotoLabelEntity(
                            name: $0.name,
                            confidence: $0.confidence,
                            photo: entity
                        )
                        context.insert(labelEntity)
                    }
                }

                let faceEmbeddings = photo.faceEmbedding
                if !photo.faceEmbedding.isEmpty {

                    entity.faceEmbeddings.forEach { context.delete($0) }

                    faceEmbeddings.forEach {
                        let labelEntity = FaceEmbeddingEntity.from(
                            domain: $0,
                            photo: entity
                        )
                        context.insert(labelEntity)
                    }
                }

                let animalEmbeddings = photo.animalEmbedding
                if !photo.animalEmbedding.isEmpty {

                    entity.animalEmbeddings.forEach { context.delete($0) }

                    animalEmbeddings.forEach {
                        let animalEmbeddingEntity = AnimalEmbeddingEntity.from(
                            domain: $0,
                            photo: entity
                        )
                        context.insert(animalEmbeddingEntity)
                    }
                }

                if marksAnalyzed {
                    entity.analyzedAt = Date()
                }
                try context.save()
            }
        }.value
    }

    public func fetchPhotos(page: Int = -1, pageSize: Int = 300) throws -> [Photo] {
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )

        if page >= 0 {
            fetchDescriptor.fetchLimit = pageSize
            fetchDescriptor.fetchOffset = page * pageSize
        }

        return try context.fetch(fetchDescriptor).map { $0.toDomain() }
    }

    public func fetchPhotoCount() throws -> Int {
        let context = ModelContext(container)
        let fetchDescriptor = FetchDescriptor<PhotoEntity>()
        return try context.fetchCount(fetchDescriptor)
    }

    /// 저장된 사진 id 전체 — id 칸만 읽는다
    public func fetchIds() throws -> [String] {
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>()
        fetchDescriptor.propertiesToFetch = [\.localIdentifier]
        return try context.fetch(fetchDescriptor).map { $0.localIdentifier }
    }

    public func fetchAnalyzed() throws -> [String] {
        try clearLegacyAnalyzedAtIfNeeded()
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.analyzedAt != nil }
        )
        fetchDescriptor.propertiesToFetch = [\.localIdentifier]
        return try context.fetch(fetchDescriptor).map { $0.localIdentifier }
    }

    public func fetchAnalyzed(among identifiers: [String]) throws -> [String] {
        try clearLegacyAnalyzedAtIfNeeded()
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.analyzedAt != nil && identifiers.contains($0.localIdentifier) }
        )
        fetchDescriptor.propertiesToFetch = [\.localIdentifier]
        return try context.fetch(fetchDescriptor).map { $0.localIdentifier }
    }

    public func fetchAnalyzedCount(among identifiers: [String]) throws -> Int {
        try clearLegacyAnalyzedAtIfNeeded()
        let context = ModelContext(container)
        // 분석 기록을 1만 개 넘게 꺼내면 2초 걸려서(12/21) 세기만 한다 — 조건에 넣는 id 수가 너무 많지 않게 나눠서
        var count = 0
        var start = 0
        while start < identifiers.count {
            let chunk = Array(identifiers[start..<min(start + 1000, identifiers.count)])
            count += try context.fetchCount(FetchDescriptor<PhotoEntity>(
                predicate: #Predicate { $0.analyzedAt != nil && chunk.contains($0.localIdentifier) }
            ))
            start += 1000
        }
        return count
    }

    public func fetchAnalyzedCount() throws -> Int {
        try clearLegacyAnalyzedAtIfNeeded()
        let context = ModelContext(container)
        return try context.fetchCount(FetchDescriptor<PhotoEntity>(predicate: #Predicate { $0.analyzedAt != nil }))
    }

    /// 예전 버전은 이미지 불러오기 실패·주소 저장에도 analyzedAt을 찍어서, 라벨 없이 "분석함"이 된 사진이 있다 — 한 번만 지워서 다음 분석 때 다시 분석되게 한다.
    /// 지금은 실제로 분석했을 때만 찍어서 한 번 지우면 다시 안 생긴다. 매번 "라벨 1개 이상"으로 거르면 사진마다 라벨을 뒤져 2초씩 걸렸다(12/21 1만 3천 장)
    private func clearLegacyAnalyzedAtIfNeeded() throws {
        try ModelWriter.write(container) { context in
            guard !UserDefaults.standard.bool(forKey: UserDefaultsKey.legacyAnalyzedAtCleared) else { return }
            let wrong = try context.fetch(FetchDescriptor<PhotoEntity>(
                predicate: #Predicate { $0.analyzedAt != nil && $0.labels.isEmpty }
            ))
            wrong.forEach { $0.analyzedAt = nil }
            if !wrong.isEmpty { try context.save() }
            UserDefaults.standard.set(true, forKey: UserDefaultsKey.legacyAnalyzedAtCleared)
            debugLog("🧹 [분석 기록 정리] 라벨 없이 분석함으로 찍힌 사진 \(wrong.count)장 되돌림")
        }
    }

    public func fetchHasCoordinators() throws -> [Photo] {
        let context = ModelContext(container)
        let fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.longitude != nil && $0.latitude != nil }
        )
        return try context.fetch(fetchDescriptor).map { $0.toDomain() }
    }

    public func fetchPhoto(localIdentifier: String) throws -> Photo? {
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.localIdentifier == localIdentifier }
        )
        fetchDescriptor.fetchLimit = 1
        return try context.fetch(fetchDescriptor).first?.toDomain()
    }

    public func fetchLatestLocated() throws -> Photo? {
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.longitude != nil && $0.latitude != nil },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        fetchDescriptor.fetchLimit = 1
        return try context.fetch(fetchDescriptor).first?.toDomain()
    }

    public func fetchLocationUnanalyzed() throws -> [Photo] {
        let context = ModelContext(container)
        // 주소 변환이 라벨 분석과 동시에 돌아서, 분석 여부 대신 좌표 유무로 대상을 고른다
        let fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.latitude != nil && $0.isoCountryCode == nil }
        )
        return try context.fetch(fetchDescriptor).map { $0.toDomain() }
    }

    public func fetchPhotoIdentifiers(from startDate: Date, to endDate: Date) throws -> [String] {
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.createdAt >= startDate && $0.createdAt <= endDate }
        )
        fetchDescriptor.propertiesToFetch = [\.localIdentifier]
        return try context.fetch(fetchDescriptor).map { $0.localIdentifier }
    }

    public func fetchPhotoIdentifiers(after startDate: Date, through endDate: Date) throws -> [String] {
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.createdAt > startDate && $0.createdAt <= endDate }
        )
        fetchDescriptor.propertiesToFetch = [\.localIdentifier]
        return try context.fetch(fetchDescriptor).map { $0.localIdentifier }
    }

    /// 앨범에 넣을 대상 — newOnly면 아직 앨범 분류를 안 거친 사진, 아니면 전체(재생성). 완료 표시는 모든 종류가 끝난 뒤에만 찍혀서 도중에 offset이 밀리지 않는다
    public func fetchAlbumTargets(newOnly: Bool, labels: RuleLabelScope?, limit: Int, offset: Int) throws -> [Photo] {
        let context = ModelContext(container)
        var fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: newOnly ? #Predicate { $0.albumsGeneratedAt == nil } : nil,
            sortBy: [SortDescriptor(\.localIdentifier)]
        )
        fetchDescriptor.fetchLimit = limit
        fetchDescriptor.fetchOffset = offset
        let entities = try context.fetch(fetchDescriptor)
        guard let labels else { return entities.map { $0.toDomain() } }
        return try toDomainWithLabels(entities, scope: labels, context: context)
    }

    public func markAlbumTargetsGenerated() throws {
        try ModelWriter.write(container) { context in
            // 좌표는 있는데 주소를 아직 못 받은 사진(주소 요청 실패)은 미룬다 — 다음 분석에서 주소를 받으면 지역·여행 앨범에 들어가게
            let fetchDescriptor = FetchDescriptor<PhotoEntity>(
                predicate: #Predicate { $0.albumsGeneratedAt == nil }
            )
            let now = Date()
            for entity in try context.fetch(fetchDescriptor) where entity.latitude == nil || entity.isoCountryCode != nil {
                entity.albumsGeneratedAt = now
            }
            try context.save()
        }
    }

    // 아직 비슷한 사진 비교를 안 거친 사진 전체(시간 윈도우 때문에 페이징 안 함) — 영상 제외
    public func fetchSimilarUnchecked() throws -> [Photo] {
        let context = ModelContext(container)
        let fetchDescriptor = FetchDescriptor<PhotoEntity>(
            predicate: #Predicate { $0.similarCheckedAt == nil && !$0.isVideo }
        )
        return try context.fetch(fetchDescriptor).map { $0.toDomain() }
    }

    public func markSimilarChecked(identifiers: [String]) throws {
        try ModelWriter.write(container) { context in
            guard !identifiers.isEmpty else { return }
            let idSet = Set(identifiers)
            let fetchDescriptor = FetchDescriptor<PhotoEntity>(
                predicate: #Predicate { idSet.contains($0.localIdentifier) }
            )
            let now = Date()
            for entity in try context.fetch(fetchDescriptor) {
                entity.similarCheckedAt = now
            }
            try context.save()
        }
    }

    public func deleteBatch(identifiers: [String]) throws {
        try ModelWriter.write(container) { context in
            guard !identifiers.isEmpty else { return }
            let idSet = Set(identifiers)
            var fetchDescriptor = FetchDescriptor<PhotoEntity>(
                predicate: #Predicate { idSet.contains($0.localIdentifier) }
            )
            fetchDescriptor.relationshipKeyPathsForPrefetching = [\.albums]
            let entities = try context.fetch(fetchDescriptor)
            guard !entities.isEmpty else { return }

            // 앨범마다 몇 장 빠지는지만 센다 — 큰 앨범(수천 장)의 사진 전체를 읽어 비교하지 않는다
            var touchedAlbums: [UUID: (album: AlbumEntity, removed: Int)] = [:]
            for entity in entities {
                for album in entity.albums {
                    touchedAlbums[album.id, default: (album, 0)].removed += 1
                }
            }

            // 앨범 쪽 연결(album.photos)은 사진을 지우면 저장할 때 SwiftData가 끊는다(nullify, 12/25 Mac에서 확인)
            for entity in entities {
                context.delete(entity)
            }
            for (album, removed) in touchedAlbums.values {
                album.photoCount = max(0, album.photoCount - removed)
            }
            try context.save()

            // 대표사진이 지워진 앨범만 다시 고른다 — 저장 뒤라 지운 사진은 album.photos와 DB 조회에서 빠져 있다
            let coverMissing = touchedAlbums.values.map(\.album).filter { album in
                album.coverPhotoIdentifier.map { idSet.contains($0) } ?? false
            }
            guard !coverMissing.isEmpty else { return }
            for album in coverMissing {
                try album.replaceDeletedCover(context: context)
            }
            try context.save()
        }
    }

    /// 사진들의 라벨을 한 번에 조회해 붙인다 — 사진마다 labels 관계를 읽으면 사진 수만큼 쿼리가 나간다(N+1). 얼굴 임베딩은 이 조회를 쓰는 곳에서 안 읽어서 뺐다
    /// 규칙에 쓰이는 라벨만 읽는다 — 전체(13,000장에 약 15만 개)를 다 읽으면 컬렉션 고르기 30초 중 23초가 여기 들었다
    private func toDomainWithLabels(_ entities: [PhotoEntity], scope: RuleLabelScope, context: ModelContext) throws -> [Photo] {
        let names = scope.names
        let minConfidence = scope.minConfidence
        var labelsByPhoto: [String: [PhotoLabel]] = [:]
        // 전체 대상 조회(limit: Int.max)는 수만 장이라 IN 조건이 너무 길어지지 않게 나눠서 조회한다
        let chunkSize = 500
        for start in stride(from: 0, to: entities.count, by: chunkSize) {
            let ids = entities[start..<min(start + chunkSize, entities.count)].map(\.localIdentifier)
            let descriptor = FetchDescriptor<PhotoLabelEntity>(
                predicate: #Predicate { label in
                    label.confidence >= minConfidence && names.contains(label.name)
                        && (label.photo.flatMap { ids.contains($0.localIdentifier) } ?? false)
                }
            )
            for label in try context.fetch(descriptor) {
                guard let photoId = label.photo?.localIdentifier else { continue }
                labelsByPhoto[photoId, default: []].append(label.toDomain())
            }
        }
        return entities.map { entity in
            var photo = entity.toDomain()
            photo.labels = labelsByPhoto[entity.localIdentifier] ?? []
            return photo
        }
    }
}
