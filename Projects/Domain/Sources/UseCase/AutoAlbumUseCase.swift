//
//  AutoAlbumUseCase.swift
//  Domain
//
//  Created by sanghyeon on 3/22/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public protocol AutoAlbumUseCase {
    /// fullRegenerate: true면 전체 사진을, false면 아직 앨범에 안 넣은 사진만 넣는다 — 앨범 만드는 함수는 같다
    func generateAllAlbums(fullRegenerate: Bool) -> AsyncThrowingStream<ProgressAlbum, Error>

    // MARK: - 점진적 앨범 노출용 (분석 진행 중 단계별로 호출)

    /// 날짜 앨범만 즉시 생성 — 기본 스캔 직후 호출
    func createDateAlbumsEarly() async throws
    /// 영상만 모은 단일 앨범 — 기본 스캔 직후 호출
    func createMediaAlbumsEarly() async throws
    /// 여행 + 지역 앨범 — 주소(지오코딩) 스트림이 끝나면 호출
    func createTravelAlbumsEarly() async throws
    /// 카테고리 앨범 — 라벨 스트림과 지역이 끝나면 호출
    func createCategoryAlbumsEarly() async throws
    /// 모든 앨범 단계가 끝난 뒤 한 번 — 이번에 넣은 사진을 "앨범 분류 완료"로 표시한다(도중에 실패하면 부르지 않아 다음 분석에서 다시 들어간다)
    func finishAlbumGeneration() async throws
    /// 얼굴/동물 앨범 + 여행자 연결 — onProgress는 앨범 생성 진행률만
    func createPersonAndSimilarAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws
    /// 비슷한 사진 탐지 — 임베딩 추출과 비교가 대부분이라 분석 게이지의 일부로 보여준다
    func detectDuplicatePhotos(onProgress: @escaping @Sendable (Double) -> Void) async throws

    // 개별 재생성 — onProgress는 각자 0~1
    func createDateAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws
    func createLocationAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws
    func createCategoryAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws
    func createFaceAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws
    func createAnimalAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws
    /// 여행 앨범을 전부 지우고 좌표 있는 사진 전체로 다시 만든다(편집한 여행 포함)
    func rebuildAllTravelAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws
    func createSimilarAlbum(onProgress: @escaping @Sendable (Double) -> Void) async throws
    func deletePhotos(onProgress: @escaping @Sendable (Double) -> Void) async throws
    /// types의 자동 앨범을 순서대로 지운다 — "all"이면 전체 자동 앨범
    func deleteAutoAlbums(from types: [String], onProgress: @escaping @Sendable (Double) -> Void) async throws
}

extension AutoAlbumUseCase {
    public func generateAllAlbums() -> AsyncThrowingStream<ProgressAlbum, Error> {
        generateAllAlbums(fullRegenerate: false)
    }
}

public final class DefaultAutoAlbumUseCase: AutoAlbumUseCase {

    private let photoDataRepository: PhotoDataRepository
    private let photoLibraryRepository: PhotoLibraryRepository
    private let albumDataRepository: AlbumDataRepository
    private let photoCategoryRepository: PhotoCategoryRepository
    private let userDefaultRepository: UserDefaultRepository
    private let travelRepository: TravelDetectionRepository
    private let homeZoneRepository: HomeZoneRepository
    private let faceClusterRepository: FaceClusterRepository
    private let animalClusterRepository: AnimalClusterRepository
    private let similarRepository: SimilarPhotoClusterRepository

    // 날짜/주소/카테고리 분류의 페이지 크기
    private let classificationPageSize = 300

    public init(
        photoDataRepository: PhotoDataRepository,
        photoLibraryRepository: PhotoLibraryRepository,
        albumDataRepository: AlbumDataRepository,
        photoCategoryRepository: PhotoCategoryRepository,
        userDefaultRepository: UserDefaultRepository,
        travelRepository: TravelDetectionRepository,
        homeZoneRepository: HomeZoneRepository,
        faceClusterRepository: FaceClusterRepository,
        animalClusterRepository: AnimalClusterRepository,
        similarRepository: SimilarPhotoClusterRepository
    ) {
        self.photoDataRepository = photoDataRepository
        self.photoLibraryRepository = photoLibraryRepository
        self.albumDataRepository = albumDataRepository
        self.photoCategoryRepository = photoCategoryRepository
        self.userDefaultRepository = userDefaultRepository
        self.travelRepository = travelRepository
        self.homeZoneRepository = homeZoneRepository
        self.faceClusterRepository = faceClusterRepository
        self.animalClusterRepository = animalClusterRepository
        self.similarRepository = similarRepository
    }

    // MARK: - 통합 파이프라인

    /// 앨범 넣을 사진 범위 — 분석하기는 아직 앨범에 안 넣은 사진, 재생성은 (그 종류 앨범을 지운 뒤) 전체 사진.
    /// 종류마다 앨범 만드는 함수는 하나고 범위만 다르게 넘긴다 — 앨범이 없으면 전부 새 사진이라 "처음 만들기"도 같은 흐름이다
    private enum AlbumTargetScope {
        case newPhotos
        case allPhotos
    }

    /// 전체 재생성: 날짜 → 영상 → 지역 → 카테고리 → 얼굴 → 동물 → 여행(+여행자 연결) → 비슷한 사진 → 완료 표시
    public func generateAllAlbums(fullRegenerate: Bool) -> AsyncThrowingStream<ProgressAlbum, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let scope: AlbumTargetScope = fullRegenerate ? .allPhotos : .newPhotos
                    let totalSteps = 5.0
                    let overallStartedAt = Date()
                    debugLog("🚀 [전체 재생성] 시작 — fullRegenerate: \(fullRegenerate), \(overallStartedAt)")

                    try Task.checkCancellation()
                    // 날짜 25% / 지역 25% / 카테고리 50%
                    try addToDateAlbums(scope) { ratio in
                        continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: ratio * 0.25 * (1 / totalSteps)))
                    }
                    try await addToMediaAlbums(scope)
                    try addToLocationAlbums(scope) { ratio in
                        continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: (0.25 + ratio * 0.25) * (1 / totalSteps)))
                    }
                    try await addToCategoryAlbums(scope) { ratio in
                        continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: (0.5 + ratio * 0.5) * (1 / totalSteps)))
                    }
                    continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: 1 / totalSteps))

                    try Task.checkCancellation()
                    try await createFaceAlbumsCore { ratio in
                        continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: 1 / totalSteps + ratio * (1 / totalSteps)))
                    }
                    continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: 2 / totalSteps))

                    try Task.checkCancellation()
                    try await createAnimalAlbumsCore { ratio in
                        continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: 2 / totalSteps + ratio * (1 / totalSteps)))
                    }
                    continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: 3 / totalSteps))

                    // 여행자 연결에 얼굴/동물 앨범이 필요해서 그 다음에 만든다
                    try Task.checkCancellation()
                    try await addToTravelAlbums(scope)
                    try await linkTravelersToTravelAlbumsCore()
                    continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: 4 / totalSteps))

                    try Task.checkCancellation()
                    try await updateSimilarAlbumsIncrementalCore(fullRegenerate: fullRegenerate) { ratio in
                        continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: 4 / totalSteps + ratio * (1 / totalSteps)))
                    }
                    continuation.yield(ProgressAlbum(step: .creatingAlbums, ratio: 1.0))

                    try await finishAlbumGeneration()
                    try albumDataRepository.syncAlbums()
                    try await userDefaultRepository.saveLocationAnalyzedDate()

                    let finishedAt = Date()
                    debugLog("🚀 [전체 재생성] 완료 — \(finishedAt), 총 \(String(format: "%.1f", finishedAt.timeIntervalSince(overallStartedAt)))초")
                    continuation.yield(ProgressAlbum(step: .completed, ratio: 1.0))
                    continuation.finish()
                } catch {
                    debugLog("🚀 [전체 재생성] 실패 — \(Date())")
                    continuation.finish(throwing: error)
                }
            }
            // 소비하는 쪽이 취소되면 안쪽 Task도 멈추게 한다
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - 점진적 앨범 노출용

    public func createDateAlbumsEarly() async throws {
        try addToDateAlbums(.newPhotos)
        try albumDataRepository.syncAlbums()
    }

    public func createMediaAlbumsEarly() async throws {
        try await addToMediaAlbums(.newPhotos)
        try albumDataRepository.syncAlbums()
    }

    public func createTravelAlbumsEarly() async throws {
        let changedTripIds = try await addToTravelAlbums(.newPhotos)
        // 지역은 주소만 있으면 돼서 라벨을 기다리지 않고 여행 다음에 처리한다
        try addToLocationAlbums(.newPhotos)
        // 얼굴/동물이 먼저 끝났을 수 있어서 바뀐 여행은 여기서도 연결한다(나머지 여행은 얼굴/동물 단계가 연결)
        try await linkTravelersToTravelAlbumsCore(onlyAlbumIds: changedTripIds)
        try albumDataRepository.syncAlbums()
        try await userDefaultRepository.saveLocationAnalyzedDate()
    }

    public func createCategoryAlbumsEarly() async throws {
        try await addToCategoryAlbums(.newPhotos)
        try albumDataRepository.syncAlbums()
    }

    public func finishAlbumGeneration() async throws {
        try photoDataRepository.markAlbumTargetsGenerated()
        try await userDefaultRepository.saveAnalyzedDate()
    }

    public func createPersonAndSimilarAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        // 얼굴 45% / 동물 45% / 여행자 연결 10%
        try await createFaceAlbumsCore { ratio in onProgress(ratio * 0.45) }
        try await createAnimalAlbumsCore { ratio in onProgress(0.45 + ratio * 0.45) }
        // 여행 앨범이 먼저 만들어졌을 수 있어서 여기서도 연결한다
        try await linkTravelersToTravelAlbumsCore { onProgress(0.9 + $0 * 0.1) }
        onProgress(1.0)
    }

    public func detectDuplicatePhotos(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try await updateSimilarAlbumsIncrementalCore(onProgress: onProgress)
    }

    // MARK: - 앨범 타입별 단독 재생성

    // 개별 재생성 — 해당 타입 앨범을 지우고 전체 사진으로 분석하기와 같은 함수를 돌린다
    public func createDateAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try self.albumDataRepository.deleteAutoAlbums(by: "date")
        try addToDateAlbums(.allPhotos, onProgress: onProgress)
        try albumDataRepository.syncAlbums()
    }

    public func createLocationAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try self.albumDataRepository.deleteAutoAlbums(by: "location")
        try addToLocationAlbums(.allPhotos, onProgress: onProgress)
        try albumDataRepository.syncAlbums()
    }

    // 영상·라이브·연사는 화면에서 "컬렉션" 섹션에 같이 보여서 재생성도 같이 한다
    public func createCategoryAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        for from in ["category"] + Album.mediaFromValues {
            try self.albumDataRepository.deleteAutoAlbums(by: from)
        }
        try await addToCategoryAlbums(.allPhotos, onProgress: onProgress)
        try await addToMediaAlbums(.allPhotos)
        try albumDataRepository.syncAlbums()
    }

    public func createFaceAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try self.albumDataRepository.deleteAutoAlbums(by: "face")
        try await createFaceAlbumsCore { onProgress($0 * 0.9) }
        // 새 인물 앨범은 id가 바뀌어서 여행 동행자 연결을 다시 채운다
        try await linkTravelersToTravelAlbumsCore { onProgress(0.9 + $0 * 0.1) }
        try albumDataRepository.syncAlbums()
    }

    public func createAnimalAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try self.albumDataRepository.deleteAutoAlbums(by: "animal")
        try await createAnimalAlbumsCore { onProgress($0 * 0.9) }
        try await linkTravelersToTravelAlbumsCore { onProgress(0.9 + $0 * 0.1) }
        try albumDataRepository.syncAlbums()
    }

    public func createSimilarAlbum(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try albumDataRepository.deleteAutoAlbums(by: "similar")
        try await updateSimilarAlbumsIncrementalCore(fullRegenerate: true, onProgress: onProgress)
        try albumDataRepository.syncAlbums()
    }

    public func rebuildAllTravelAlbums(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try albumDataRepository.deleteAutoAlbums(by: "travel")
        try await addToTravelAlbums(.allPhotos) { onProgress($0 * 0.9) }
        // 지우면서 끊긴 여행자 연결을 다시 채운다
        try await linkTravelersToTravelAlbumsCore { onProgress(0.9 + $0 * 0.1) }
        try albumDataRepository.syncAlbums()
        onProgress(1.0)
    }

    public func deletePhotos(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try self.albumDataRepository.deleteAll(onProgress: onProgress)
        try await userDefaultRepository.resetAnalyzedDate()
    }

    public func deleteAutoAlbums(from types: [String], onProgress: @escaping @Sendable (Double) -> Void) async throws {
        for (index, type) in types.enumerated() {
            try albumDataRepository.deleteAutoAlbums(by: type) { ratio in
                onProgress((Double(index) + ratio) / Double(types.count))
            }
        }
    }

    // MARK: - 앨범 넣기 (종류마다 하나 — 분석하기·재생성 공용)

    /// 재생성 진행률 중 스캔 몫 — 스캔 80% / 쓰기 20%
    private func scanRatio(processed: Int, total: Int) -> Double {
        guard total > 0 else { return 0.8 }
        return min(Double(processed) / Double(total), 1) * 0.8
    }

    /// 범위 안 사진을 페이지로 나눠 넘긴다 — 분류 완료 표시는 모든 종류가 끝난 뒤(finishAlbumGeneration)에만 찍혀서 도중에 offset이 밀리지 않는다
    private func forEachTargetPage(
        _ scope: AlbumTargetScope,
        labels: RuleLabelScope? = nil,
        onProgress: (Double) -> Void,
        _ body: ([Photo]) throws -> Void
    ) throws {
        // 진행률은 총량을 아는 재생성에서만 의미 있다
        let total = scope == .allPhotos ? ((try? photoDataRepository.fetchPhotoCount()) ?? 0) : 0
        var offset = 0
        while true {
            let photos = try photoDataRepository.fetchAlbumTargets(
                newOnly: scope == .newPhotos, labels: labels, limit: classificationPageSize, offset: offset
            )
            if photos.isEmpty { break }
            try body(photos)
            offset += photos.count
            onProgress(scanRatio(processed: offset, total: total))
        }
    }

    /// 모아 둔 앨범별 사진을 앨범마다 한 번에 쓴다
    private func writeAlbumPhotos(_ albumPhotoMap: [UUID: [String]], albums: [Album], logTag: String, onProgress: (Double) -> Void) throws {
        for (index, (albumId, photoIdentifiers)) in albumPhotoMap.enumerated() {
            try albumDataRepository.addPhotos(albumId: albumId, photoIdentifiers: photoIdentifiers)
            debugLog("\(logTag) '\(albums.first { $0.id == albumId }?.displayName ?? albumId.uuidString)'에 \(photoIdentifiers.count)장 추가")
            onProgress(0.8 + 0.2 * Double(index + 1) / Double(albumPhotoMap.count))
        }
    }

    private func addToDateAlbums(_ scope: AlbumTargetScope, onProgress: (Double) -> Void = { _ in }) throws {
        let startedAt = Date()
        var albums = try albumDataRepository.fetchAll(from: "date")
        var albumPhotoMap: [UUID: [String]] = [:]

        try forEachTargetPage(scope, onProgress: onProgress) { photos in
            for year in Set(photos.compactMap { $0.year }) where !albums.contains(where: { $0.name == year }) {
                let album = Album(
                    name: year,
                    displayName: "\(year)",
                    isAuto: true,
                    keywords: ["\(year)", "\(year)년"],
                    photoCount: 0,
                    from: "date"
                )
                if let saved = try albumDataRepository.saveAlbum(album: album) {
                    albums.append(saved)
                }
            }
            for album in albums {
                let matched = photos
                    .filter { album.keywords.contains($0.year ?? "") }
                    .map { $0.localIdentifier }
                guard !matched.isEmpty else { continue }
                albumPhotoMap[album.id, default: []].append(contentsOf: matched)
            }
        }

        try writeAlbumPhotos(albumPhotoMap, albums: albums, logTag: "📅 [날짜]", onProgress: onProgress)
        debugLog("📅 [날짜] 완료 — \(String(format: "%.1f", Date().timeIntervalSince(startedAt)))초")
    }

    // 영상·라이브·연사는 분석 대상이 아니라 종류별 앨범 하나씩에 모은다 — 사진이 1장이라도 있는 종류만 만든다
    private func addToMediaAlbums(_ scope: AlbumTargetScope) async throws {
        // 라이브·연사 여부는 DB에 없어서 사진 앱에 조건으로 물어 둔다
        let liveIds = Set(try await photoLibraryRepository.fetchLivePhotoIds())
        let burstIds = Set(try await photoLibraryRepository.fetchBurstPhotoIds())
        var idsByKind: [String: [String]] = [:]

        try forEachTargetPage(scope, onProgress: { _ in }) { photos in
            for photo in photos {
                let id = photo.localIdentifier
                if photo.isVideo { idsByKind["video", default: []].append(id) }
                if liveIds.contains(id) { idsByKind["live", default: []].append(id) }
                if burstIds.contains(id) { idsByKind["burst", default: []].append(id) }
            }
        }

        // 순서·키는 Album.mediaFromValues와 같게
        let kinds: [(name: String, displayName: String)] = [
            ("video", "영상"),
            ("live", "라이브 포토"),
            ("burst", "연사")
        ]
        for kind in kinds {
            guard let ids = idsByKind[kind.name], !ids.isEmpty else { continue }
            // 내부 이름·from 모두 종류 키 — 화면에서 from으로 컬렉션 섹션 맨 뒤에 묶는다
            let album = Album(
                name: kind.name,
                displayName: kind.displayName,
                isAuto: true,
                photoCount: 0,
                from: kind.name
            )
            if let saved = try albumDataRepository.saveAlbum(album: album, returnExist: true) {
                try albumDataRepository.addPhotos(albumId: saved.id, photoIdentifiers: ids)
            }
        }
    }

    /// 주소 키로 묶어 지역 앨범에 넣는다
    private func addToLocationAlbums(_ scope: AlbumTargetScope, onProgress: (Double) -> Void = { _ in }) throws {
        let startedAt = Date()
        var albums = try albumDataRepository.fetchAll(from: "location")
        var albumPhotoMap: [UUID: [String]] = [:]

        try forEachTargetPage(scope, onProgress: onProgress) { photos in
            var addressCount: [String: [String]] = [:]
            for photo in photos {
                guard let address = photo.address, let (key, addressText) = addressKeyValue(address) else { continue }
                if !addressText.isEmpty && !addressCount[key, default: []].contains(addressText) {
                    addressCount[key, default: []].append(addressText)
                }
            }
            for (address, areas) in addressCount {
                let album = Album(
                    name: address,
                    displayName: address,
                    isAuto: true,
                    keywords: areas,
                    photoCount: 0,
                    from: "location"
                )
                if let saved = try albumDataRepository.saveAlbum(album: album) {
                    albums.append(saved)
                }
            }
            for album in albums {
                let matched = photos
                    .filter {
                        if let address = $0.address, let (_, addressText) = addressKeyValue(address) {
                            return album.keywords.contains(addressText)
                        }
                        return false
                    }
                    .map { $0.localIdentifier }
                guard !matched.isEmpty else { continue }
                albumPhotoMap[album.id, default: []].append(contentsOf: matched)
            }
        }

        try writeAlbumPhotos(albumPhotoMap, albums: albums, logTag: "📍 [지역]", onProgress: onProgress)
        debugLog("📍 [지역] 완료 — \(String(format: "%.1f", Date().timeIntervalSince(startedAt)))초")
    }

    /// 라벨 규칙으로 카테고리 앨범에 넣는다
    private func addToCategoryAlbums(_ scope: AlbumTargetScope, onProgress: (Double) -> Void = { _ in }) async throws {
        let startedAt = Date()
        let ruleCategories: [String: AlbumRule] = try await photoCategoryRepository.fetchRuleCategories()
        var albums = try albumDataRepository.fetchAll(from: "category")
        var albumPhotoMap: [UUID: [String]] = [:]

        try forEachTargetPage(scope, labels: RuleLabelScope(rules: ruleCategories.values), onProgress: onProgress) { photos in
            // 이미 있는 앨범은 저장 시도(매번 조회)할 필요 없다
            for (albumName, rule) in ruleCategories where !albums.contains(where: { $0.name == albumName }) {
                guard photos.contains(where: { matchesRule($0, rule: rule) }) else { continue }
                let album = Album(
                    name: albumName,
                    displayName: albumName,
                    isAuto: true,
                    photoCount: 0,
                    from: "category"
                )
                if let saved = try albumDataRepository.saveAlbum(album: album) {
                    albums.append(saved)
                }
            }
            for album in albums {
                guard let rule = ruleCategories[album.name] else { continue }
                let matched = photos
                    .filter { matchesRule($0, rule: rule) }
                    .map { $0.localIdentifier }
                guard !matched.isEmpty else { continue }
                albumPhotoMap[album.id, default: []].append(contentsOf: matched)
            }
        }

        let scanSeconds = Date().timeIntervalSince(startedAt)
        try writeAlbumPhotos(albumPhotoMap, albums: albums, logTag: "🏷️ [컬렉션]", onProgress: onProgress)
        debugLog("🏷️ [컬렉션] 완료 — 고르기 \(String(format: "%.1f", scanSeconds))초 / 총 \(String(format: "%.1f", Date().timeIntervalSince(startedAt)))초")
    }

    private func createFaceAlbumsCore(onProgress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        debugLog("🙂 [얼굴 앨범] 시작")
        let faceStartedAt = Date()
        try await faceClusterRepository.clusterAndSaveAlbums(onProgress: onProgress)
        try albumDataRepository.syncAlbums()
        debugLog("🙂 [얼굴 앨범] 완료 — \(String(format: "%.1f", Date().timeIntervalSince(faceStartedAt)))초")
    }

    private func createAnimalAlbumsCore(onProgress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        debugLog("🐾 [동물 앨범] 시작")
        let animalStartedAt = Date()
        try await animalClusterRepository.clusterAndSaveAlbums(onProgress: onProgress)
        try albumDataRepository.syncAlbums()
        debugLog("🐾 [동물 앨범] 완료 — \(String(format: "%.1f", Date().timeIntervalSince(animalStartedAt)))초")
    }

    /// 여행 — 분석하기·재생성 공용. 여행은 늘어나거나 합쳐지기만 하고, 새 사진 때문에 쪼개지거나 지워지지 않는다
    /// 1) 넣을 사진 확인 → 2) 위치 있는 새 사진이 있으면 위치 사진 전체를 여행 조건으로 묶어 새 사진이 든 묶음만 본다
    /// → 3) 기존 여행과 기간이 겹치면 그 여행을 늘리고(여러 개면 합침), 아니면 새 여행 → 4) 여행 기간 안의 새 사진(위치 없어도) 넣기
    /// 재생성은 여행을 지운 뒤 전체 사진을 넘겨서, 모든 묶음이 새 여행이 된다
    /// onProgress: 홈존 10% / 묶기 70% / 저장 20%
    /// - Returns: 늘어나거나 새로 생긴 여행 앨범 id — 여행자 연결을 그것만 다시 하도록
    @discardableResult
    private func addToTravelAlbums(_ scope: AlbumTargetScope, onProgress: (Double) -> Void = { _ in }) async throws -> Set<UUID> {
        let startedAt = Date()
        let targets = try photoDataRepository.fetchAlbumTargets(newOnly: scope == .newPhotos, labels: nil, limit: Int.max, offset: 0)
        guard !targets.isEmpty else {
            onProgress(1.0)
            return []
        }
        let newIds = Set(targets.map(\.localIdentifier))
        var trips = try albumDataRepository.fetchAll(from: "travel").filter { $0.startDate != nil && $0.endDate != nil }
        var changedIds = Set<UUID>()
        // 내부 이름 "장소 N"이 기존 앨범과 겹치지 않게 번호를 이어서 매긴다
        var placeCounts = placeCounts(of: trips)

        let hasNewLocated = targets.contains { $0.latitude != nil && $0.longitude != nil }
        if hasNewLocated {
            try analyzeIfNeeded()
            let homeZones = try fetchHomeZones()
            // 이어지는 여행·주변 사진까지 같은 규칙으로 보려고 위치 사진 전체를 묶는다(묶기 자체는 빠르다)
            let located = try photoDataRepository.fetchHasCoordinators().map { PhotoLocationSnapshot(from: $0) }
            debugLog("🏠 이번 여행 판정에 사용되는 홈존 \(homeZones.count)개")
            onProgress(0.1)

            let clusters = try await travelRepository.detect(from: located, homeZones: homeZones) { ratio in
                onProgress(0.1 + 0.7 * ratio)
            }
            let affected = clusters
                .filter { cluster in cluster.photos.contains { newIds.contains($0.localIdentifier) } }
                .sorted { $0.startDate < $1.startDate }
            debugLog("🧳 [여행앨범] 위치 사진 \(located.count)장 → 묶음 \(clusters.count)개 중 새 사진이 든 묶음 \(affected.count)개")

            for (index, cluster) in affected.enumerated() {
                defer { onProgress(0.8 + 0.2 * Double(index + 1) / Double(affected.count)) }
                let overlapping = trips.filter { $0.startDate! <= cluster.endDate && cluster.startDate <= $0.endDate! }
                if overlapping.isEmpty {
                    if let saved = try saveNewTrip(cluster, placeCounts: &placeCounts) {
                        trips.append(saved)
                        changedIds.insert(saved.id)
                    }
                } else {
                    let kept = try growTrip(overlapping, toCover: cluster)
                    trips.removeAll { trip in overlapping.contains { $0.id == trip.id } }
                    trips.append(kept)
                    changedIds.insert(kept.id)
                }
            }
        }

        // 여행 기간 안에 찍힌 새 사진은 위치가 없어도 넣는다(재생성에서 기간 사진을 다 넣는 것과 같게) — 이미 든 사진은 addPhotos가 거른다
        for trip in trips {
            let inRange = targets
                .filter { $0.createdAt >= trip.startDate! && $0.createdAt <= trip.endDate! }
                .map(\.localIdentifier)
            guard !inRange.isEmpty else { continue }
            try albumDataRepository.addPhotos(albumId: trip.id, photoIdentifiers: inRange)
            changedIds.insert(trip.id)
        }

        try albumDataRepository.syncAlbums()
        debugLog("🧳 [여행앨범] 완료 — 바뀐 여행 \(changedIds.count)개, \(String(format: "%.1f", Date().timeIntervalSince(startedAt)))초")
        return changedIds
    }

    /// 겹치는 기존 여행들을 묶음 기간까지 늘린다 — 여러 개면 이름을 직접 바꾼 여행(없으면 가장 이른 여행)에 합친다
    /// 원래 기간 안의 예전 사진은 다시 넣지 않는다(사용자가 뺀 사진을 되살리지 않게) — 그 안의 새 사진은 호출하는 쪽이 넣는다
    private func growTrip(_ overlapping: [Album], toCover cluster: TravelCluster) throws -> Album {
        let byStart = overlapping.sorted { $0.startDate! < $1.startDate! }
        let kept = byStart.first(where: { $0.isRenamed }) ?? byStart[0]
        let absorbed = byStart.filter { $0.id != kept.id }

        let newStart = min(byStart[0].startDate!, cluster.startDate)
        let newEnd = max(byStart.map { $0.endDate! }.max()!, cluster.endDate)

        // 원래 기간들(겹치면 하나로) 밖으로 새로 덮이는 구간의 사진 — 위치 유무 상관없이
        var covered: [(start: Date, end: Date)] = []
        for trip in byStart {
            if let last = covered.last, trip.startDate! <= last.end {
                covered[covered.count - 1].end = max(last.end, trip.endDate!)
            } else {
                covered.append((trip.startDate!, trip.endDate!))
            }
        }
        var addIds = Set<String>()
        if newStart < covered[0].start {
            addIds.formUnion(try photoDataRepository.fetchPhotoIdentifiers(from: newStart, to: covered[0].start.addingTimeInterval(-0.001)))
        }
        for (before, after) in zip(covered, covered.dropFirst()) {
            addIds.formUnion(try photoDataRepository.fetchPhotoIdentifiers(after: before.end, through: after.start.addingTimeInterval(-0.001)))
        }
        if let lastCovered = covered.last, newEnd > lastCovered.end {
            addIds.formUnion(try photoDataRepository.fetchPhotoIdentifiers(after: lastCovered.end, through: newEnd))
        }
        // 합쳐지는 여행의 사진은 지금 들어 있는 그대로 옮긴다
        let absorbedPhotos = try albumDataRepository.fetchPhotoIdentifiersByAlbum(ids: absorbed.map(\.id))
        addIds.formUnion(absorbedPhotos.values.flatMap { $0 })

        if !addIds.isEmpty {
            try albumDataRepository.addPhotos(albumId: kept.id, photoIdentifiers: Array(addIds))
        }
        for trip in absorbed {
            debugLog("🔀 [여행앨범] '\(trip.displayName)' → '\(kept.displayName)'에 합침")
            try albumDataRepository.delete(id: trip.id)
        }

        guard var updated = try albumDataRepository.fetchAlbum(id: kept.id) else { return kept }
        // 이름을 직접 안 바꿨으면 늘어난 기간에 맞춰 "나들이"/"여행"만 다시 정한다
        if !updated.isRenamed, let start = updated.startDate, let end = updated.endDate,
           let lastSpaceIndex = updated.name.lastIndex(of: " ") {
            updated.displayName = TravelAlbumNaming.displayName(place: String(updated.name[..<lastSpaceIndex]), startDate: start, endDate: end)
            try albumDataRepository.updateAlbum(album: updated)
        }
        debugLog("🧳 [여행앨범] '\(updated.displayName)' 늘림 — +\(addIds.count)장 후보")
        return updated
    }

    /// 묶음 하나를 새 여행 앨범으로 저장 — 3시간 이하 나들이는 만들지 않는다
    private func saveNewTrip(_ cluster: TravelCluster, placeCounts: inout [String: Int]) throws -> Album? {
        // 하루짜리는 "나들이"
        let isSingleDay = Calendar.current.isDate(cluster.startDate, inSameDayAs: cluster.endDate)
        let duration = cluster.endDate.timeIntervalSince(cluster.startDate)
        if isSingleDay && duration <= 3 * 60 * 60 {
            return nil
        }

        let place = TravelAlbumNaming.cleanAreaName(cluster.address, isoCode: cluster.isoCountryCode)
        let currentCount = placeCounts[place, default: 0]
        placeCounts[place] = currentCount + 1

        let album = Album(
            name: "\(place) \(currentCount)",
            displayName: TravelAlbumNaming.displayName(place: place, startDate: cluster.startDate, endDate: cluster.endDate),
            startDate: cluster.startDate,
            endDate: cluster.endDate,
            isAuto: true,
            coverPhotoIdentifier: cluster.photos.first?.localIdentifier,
            photoCount: cluster.photos.count,
            from: "travel"
        )
        guard let saved = try albumDataRepository.saveAlbum(album: album, returnExist: true) else { return nil }
        // 여행 기간 안의 사진은 좌표가 없어도 같이 넣는다
        let periodIds = try photoDataRepository.fetchPhotoIdentifiers(from: cluster.startDate, to: cluster.endDate)
        let allIdentifiers = Set(cluster.photos.map { $0.localIdentifier }).union(periodIds)
        try albumDataRepository.addPhotos(albumId: saved.id, photoIdentifiers: Array(allIdentifiers))
        debugLog("🧳 [여행앨범] 새 여행 '\(saved.displayName)' — \(allIdentifiers.count)장")
        return saved
    }

    /// 여행 앨범 내부 이름 "장소 N"에서 장소별 다음 번호를 뽑는다 — 새 앨범 이름이 기존 앨범과 겹치지 않게
    private func placeCounts(of albums: [Album]) -> [String: Int] {
        var placeCounts: [String: Int] = [:]
        for album in albums {
            guard let lastSpaceIndex = album.name.lastIndex(of: " "),
                  let count = Int(album.name[album.name.index(after: lastSpaceIndex)...]) else { continue }
            let place = String(album.name[..<lastSpaceIndex])
            placeCounts[place] = max(placeCounts[place] ?? 0, count + 1)
        }
        return placeCounts
    }

    /// 여행 앨범마다 함께 찍힌 얼굴/동물 앨범을 다시 계산해서 덮어쓴다 — 여러 번 불러도 안전
    /// onlyAlbumIds: 이 여행들만 다시 연결(분석하기에서 바뀐 여행) — nil이면 전부
    private func linkTravelersToTravelAlbumsCore(onlyAlbumIds: Set<UUID>? = nil, onProgress: (Double) -> Void = { _ in }) async throws {
        let travelAlbums = try albumDataRepository.fetchAll(from: "travel").filter { onlyAlbumIds?.contains($0.id) ?? true }
        guard !travelAlbums.isEmpty else {
            debugLog("🔗 [여행자 연결] 대상 여행 앨범 없음")
            onProgress(1.0)
            return
        }
        debugLog("🔗 [여행자 연결] 시작 — 여행 앨범 \(travelAlbums.count)개")
        let linkStartedAt = Date()

        // 앨범별 사진 id를 종류마다 한 번에 읽는다 — 후보 순서는 fetchAll 순서(사진 많은 순) 그대로
        let travelPhotoIdsByAlbum = try albumDataRepository.fetchPhotoIdentifiersByAlbum(from: "travel")
        let facePhotoIdsByAlbum = try albumDataRepository.fetchPhotoIdentifiersByAlbum(from: "face")
        let animalPhotoIdsByAlbum = try albumDataRepository.fetchPhotoIdentifiersByAlbum(from: "animal")
        let faceAlbumPhotoSets: [(id: UUID, photoIds: Set<String>)] = try albumDataRepository.fetchAll(from: "face")
            .map { ($0.id, facePhotoIdsByAlbum[$0.id] ?? []) }
        let animalAlbumPhotoSets: [(id: UUID, photoIds: Set<String>)] = try albumDataRepository.fetchAll(from: "animal")
            .map { ($0.id, animalPhotoIdsByAlbum[$0.id] ?? []) }
        // 진행률: 읽기 0~0.5, 여행 앨범마다 연결 0.5~1
        onProgress(0.5)

        for (index, travelAlbum) in travelAlbums.enumerated() {
            let travelPhotoIds = travelPhotoIdsByAlbum[travelAlbum.id] ?? []

            let linkedFaceAlbumIds = TravelerLinking.linkedAlbumIds(tripPhotoIds: travelPhotoIds, candidates: faceAlbumPhotoSets)
            try albumDataRepository.updateLinkedFaceAlbums(albumId: travelAlbum.id, faceAlbumIds: linkedFaceAlbumIds)

            let linkedAnimalAlbumIds = TravelerLinking.linkedAlbumIds(tripPhotoIds: travelPhotoIds, candidates: animalAlbumPhotoSets)
            try albumDataRepository.updateLinkedAnimalAlbums(albumId: travelAlbum.id, animalAlbumIds: linkedAnimalAlbumIds)
            onProgress(0.5 + 0.5 * Double(index + 1) / Double(travelAlbums.count))
        }
        debugLog("🔗 [여행자 연결] 완료 — \(String(format: "%.1f", Date().timeIntervalSince(linkStartedAt)))초")
    }

    // 비슷한 사진 — 분석하기는 아직 비교 안 한 새 사진만, 재생성(fullRegenerate)은 앨범을 지운 뒤 전체 사진을 같은 함수로 비교한다
    private func updateSimilarAlbumsIncrementalCore(
        fullRegenerate: Bool = false,
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws {
        // 새 사진부터 확인한다 — 이웃 사진은 저장소가 새 사진 주변 시간대만 읽는다
        let newPhotos = fullRegenerate ? try photoDataRepository.fetchPhotos() : try photoDataRepository.fetchSimilarUnchecked()
        guard !newPhotos.isEmpty else {
            debugLog("🪞 [비슷한 사진] 대상 없음")
            return
        }
        debugLog("🪞 [비슷한 사진] 시작 — 대상 \(newPhotos.count)장")
        let similarStartedAt = Date()

        try await similarRepository.clusterNewPhotos(newPhotos: newPhotos, onProgress: onProgress)
        try photoDataRepository.markSimilarChecked(identifiers: newPhotos.map { $0.localIdentifier })
        debugLog("🪞 [비슷한 사진] 완료 — \(String(format: "%.1f", Date().timeIntervalSince(similarStartedAt)))초")
    }

    // MARK: - 여행 관련 함수

    // 홈존 재측정 — 증분 대상 일부가 아니라 전체 좌표 사진으로 본다
    private func analyzeIfNeeded() throws {
        // 자동 측정분 날짜로만 판단한다
        let existing = try homeZoneRepository.fetchHomeZones().filter { !$0.isManual }
        if let last = existing.first, Date().timeIntervalSince(last.analyzedAt) < HomeZoneDetection.reanalyzePeriod {
            debugLog("🏠 홈존 재분석 스킵 (마지막 분석: \(last.analyzedAt), 아직 3개월 안 지남)")
            return
        }
        try analyze(from: photoDataRepository.fetchHasCoordinators().map { PhotoLocationSnapshot(from: $0) })
    }

    // 강제 재분석
    private func analyze(from photos: [PhotoLocationSnapshot]) throws {
        let zones = HomeZoneDetection.zones(from: photos).map { zone -> HomeZone in
            var zone = zone
            zone.address = zone.nearestShortAddress(in: photos)
            return zone
        }

        debugLog("🏠 홈존 분석 결과 → \(zones.count)개")
        // 0개면 기존 홈존 유지
        guard !zones.isEmpty else { return }
        for zone in zones {
            debugLog("   - \(zone.address ?? zone.addressDescription(in: photos))")
        }

        try homeZoneRepository.replaceAutoHomeZones(zones)
    }

    // 홈존 목록 반환 (여행 필터링용)
    private func fetchHomeZones() throws -> [HomeZone] {
        try homeZoneRepository.fetchHomeZones()
    }

    // MARK: - 장소 관련 함수

    private func matchesRule(_ photo: Photo, rule: AlbumRule) -> Bool {
        // 1. 전체 태그 맵 생성 (이름 검색 속도 최적화 및 원본 점수 보존)
        let labelMap = Dictionary(uniqueKeysWithValues: photo.labels.map { ($0.name, $0.confidence) })

        // [검증 2] label_filters (특정 태그의 수치 범위 제한 검사 - minConfidence 제한을 받지 않음)
        if let filters = rule.labelFilters {
            let passed = filters.allSatisfy { filter in
                let score = labelMap[filter.name] ?? 0.0
                if let min = filter.min, score < min { return false }
                if let max = filter.max, score > max { return false }
                return true
            }
            if !passed { return false }
        }

        // [검증 3] 기준 점수(minConfidence) 이상을 기록한 유효 태그들만 추출
        let validLabels = Set(photo.labels
            .filter { $0.confidence >= rule.minConfidence }
            .map { $0.name }
        )

        guard !validLabels.isEmpty else { return false }

        // [검증 4] 타입별 매칭 (AND_OR_COMBINED vs OR)
        if rule.type == "AND_OR_COMBINED", let mustHaveList = rule.mustHaveOneOf {
            return !validLabels.isDisjoint(with: Set(mustHaveList))
                && !validLabels.isDisjoint(with: Set(rule.matchTags))
        } else {
            return !validLabels.isDisjoint(with: Set(rule.matchTags))
        }
    }

    private func addressKeyValue(_ address: PhotoLocation) -> (key: String, value: String)? {
        AddressGrouping.keyValue(for: address)
    }
}
