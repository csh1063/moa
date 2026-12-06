//
//  DefaultPhotoAnalysisRepository.swift
//  Data
//
//  Created by sanghyeon on 3/17/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Domain
import CoreGraphics
import Photos

// Data 모듈
public final class DefaultPhotoAnalysisRepository: PhotoAnalysisRepository {

    // MARK: - Properties

    private let analysisService: PhotoAnalysisService
    private let libraryService: PhotoLibraryService  // 이미지 로드용
    private let geocoderService: GeocoderService
    private let networkService: NetworkService
    private let faceEmbeddingService: FaceEmbeddingService
    private let animalEmbeddingService: AnimalEmbeddingService
    /// 동시에 분석하는 사진 수
    private let maxConcurrentCount: Int

    /// 이 태그가 하나라도 있으면 동물 임베딩을 추출한다 — "동물" 카테고리 태그 중 개/고양이 관련만
    private let animalGateTags: Set<String> = [
        "animal", "dog", "pomeranian", "bichon", "chihuahua", "bulldog", "retriever", "pug", "poodle",
        "cat", "kitten"
    ]

    // MARK: - Init

    public init(
        analysisService: PhotoAnalysisService,
        libraryService: PhotoLibraryService,
        geocoderService: GeocoderService,
        networkService: NetworkService,
        faceEmbeddingService: FaceEmbeddingService,
        animalEmbeddingService: AnimalEmbeddingService,
        maxConcurrentCount: Int = 20
    ) {
        self.analysisService = analysisService
        self.libraryService = libraryService
        self.geocoderService = geocoderService
        self.networkService = networkService
        self.faceEmbeddingService = faceEmbeddingService
        self.animalEmbeddingService = animalEmbeddingService
        self.maxConcurrentCount = maxConcurrentCount
    }

    // MARK: - Public
    /// 여러 사진 동시 분석 → 진행률 스트림 반환
    public func analyze(excludingIds: [String]) -> AsyncThrowingStream<ProgressAnalysis, Error> {
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let startedAt = Date()
                    let allAssets = try await libraryService.getPhotoList().photos
                    debugLog("⏱️ [라벨] 사진첩 목록 \(allAssets.count)장 — \(String(format: "%.1f", Date().timeIntervalSince(startedAt)))초")
                    // 배열 contains는 사진첩×분석된 사진 수만큼 비교해서 수만 장이면 수십 초 걸린다 — Set으로 한 번에 찾는다
                    let excluded = Set(excludingIds)
                    // 영상은 라벨/얼굴/동물 인식 대상이 아니다
                    let photos = allAssets.filter {
                        !excluded.contains($0.asset.localIdentifier) && $0.asset.mediaType != .video
                    }
                    debugLog("⏱️ [라벨] 분석 대상 \(photos.count)장 추림 — \(String(format: "%.1f", Date().timeIntervalSince(startedAt)))초")

                    let total = photos.count
                    var completed = 0
                    #if DEBUG
                    var timingLog = AnalysisTimingLog()
                    #endif

                    // 끝나는 대로 빈자리에 다음 사진을 넣는다 — 묶음 단위로 돌리면 느린 1장(최대 8초)이 다음 묶음 시작을 붙잡는다
                    try await withThrowingTaskGroup(of: AnalyzedPhoto.self) { group in
                        var pending = photos.makeIterator()
                        for _ in 0..<maxConcurrentCount {
                            guard let photo = pending.next() else { break }
                            group.addTask { try await self.analyzePhoto(photo) }
                        }

                        for try await result in group {
                            try Task.checkCancellation()
                            if let photo = pending.next() {
                                group.addTask { try await self.analyzePhoto(photo) }
                            }

                            completed += 1
                            #if DEBUG
                            timingLog.record(result.timing, isLoaded: result.isLoaded)
                            if completed % 100 == 0 || completed == total {
                                debugLog(timingLog.summary())
                            }
                            #endif
                            let progress = Double(Double(completed)/Double(total))
                            continuation.yield(
                                ProgressAnalysis(
                                    photo: result.photo,
                                    state: progress == 1 ? .completed:.progress(progress),
                                    marksAnalyzed: result.isLoaded
                                )
                            )
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    public func geocoderAnalyze(latitude: Double, longitude: Double) async throws -> PhotoLocation? {

        let address = try await self.geocoderService.fetchAddress(
            latitude: latitude, longitude: longitude,
            locale: Locale(identifier: "ko"))

        try await Task.sleep(nanoseconds: 1_500_000_000)

        return address
    }

    /// 좌표 있는 미분석 사진의 주소를 변환해 저장한다 — 진행률 스트림
    public func locationAnalyze(_ unanalyzedIds: [String]) -> AsyncThrowingStream<ProgressAnalysis, Error> {

        return AsyncThrowingStream { continuation in
            Task.detached(priority: .userInitiated) {
                do {
                    var completed = 0

                    let assets = try await self.libraryService.getLocationPhoto(ids: unanalyzedIds)
                    let total = assets.count

                    for (_, asset) in assets.enumerated() {

                        let latitude: Double?
                        let longitude: Double?
                        let address: PhotoLocation?
                        let addressEn: PhotoLocation?

                        if let location = asset.location {
                            latitude = location.coordinate.latitude
                            longitude = location.coordinate.longitude

                            address = try await self.geocoderService.fetchAddress(
                                from: location,
                                locale: Locale(identifier: "ko"))
//                            addressEn = try await self.geocoderService.fetchAddress(
//                                from: location,
//                                id: asset.localIdentifier,
//                                locale: Locale(identifier: "en"))
                        } else {
                            latitude = nil
                            longitude = nil
                            address = nil
                        }
                        addressEn = nil

                        completed += 1
                        let progress = Double(Double(completed)/Double(total))
                        continuation.yield(
                            ProgressAnalysis(
                                photo: Photo(
                                    localIdentifier: asset.localIdentifier,
                                    createdAt: asset.creationDate ?? Date(),
                                    latitude: latitude,
                                    longitude: longitude,
                                    isoCountryCode: address?.isoCountryCode,
                                    address: address,
                                    addressEn: addressEn),
//                                labels: [],
                                state: progress == 1 ? .completed:.progress(progress)
                            )
                        )
                        try await Task.sleep(nanoseconds: 1_200_000_000)
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    /// 단일 사진 분석
    public func analyzeSingle(photoId: String) async throws -> [PhotoLabel] {
        guard let cgImage = try? await loadImage(photoId: photoId, size: 224) else {
            return []
        }
        return try await self.analysisService.analyze(image: cgImage).labels
    }

    // MARK: - Private

    private struct AnalyzedPhoto {
        let photo: Photo
        /// 이미지를 못 불러왔으면 false — 분석 끝으로 표시하지 않고 다음 분석에서 다시 시도한다
        let isLoaded: Bool
        let timing: PhotoTiming
    }

    /// 사진 한 장: 불러오기 → 라벨 → (사람 있으면) 얼굴 임베딩 → (개/고양이 있으면) 동물 임베딩
    private func analyzePhoto(_ photo: PhotoAssetEntity) async throws -> AnalyzedPhoto {
        let photoId = photo.asset.localIdentifier
        let (year, month): (String?, String?) = {
            guard let date = photo.asset.creationDate else { return (nil, nil) }
            let components = Calendar.current.dateComponents([.year, .month], from: date)
            return (components.year.map { String($0) }, components.month.map { String($0) })
        }()

        var timing = PhotoTiming()
        var stepStartedAt = Date()
        func lap() -> Double {
            let elapsed = Date().timeIntervalSince(stepStartedAt)
            stepStartedAt = Date()
            return elapsed
        }

        let labels: [PhotoLabel]
        let embedding: [FaceEmbedding]
        let animalEmbedding: [AnimalEmbedding]
        let image = try? await loadImage(photoId: photoId)
        timing.load = lap()
        if let image {
            let analysis = try await analysisService.analyze(image: image)
            labels = analysis.labels
            timing.label = lap()

            if labels.contains(where: { $0.name == "has_people" || $0.name == "people" || $0.name == "many_people" }) {
                embedding = await faceEmbeddingService.extractEmbeddings(from: image, faces: analysis.faces)
                timing.face = lap()
            } else {
                embedding = []
            }

            if labels.contains(where: { animalGateTags.contains($0.name) }) {
                animalEmbedding = await animalEmbeddingService.extractEmbeddings(from: image)
                timing.animal = lap()
            } else {
                animalEmbedding = []
            }
        } else {
            labels = []
            embedding = []
            animalEmbedding = []
        }

        debugLog("id: \(photoId) / year: \(year ?? "?"), month: \(month ?? "?")")
        debugLog("labels: \(labels.map { $0.name }.joined(separator: ", "))")

        let newPhoto = Photo(
            localIdentifier: photo.asset.localIdentifier,
            createdAt: photo.asset.creationDate ?? Date(),
            latitude: photo.asset.location?.coordinate.latitude,
            longitude: photo.asset.location?.coordinate.longitude,
            year: year,
            month: month,
            labels: labels,
            faceEmbedding: embedding,
            animalEmbedding: animalEmbedding
        )
        return AnalyzedPhoto(photo: newPhoto, isLoaded: image != nil, timing: timing)
    }

    private func loadImage(photoId: String, size: CGFloat = 2048) async throws -> CGImage? {
        try await libraryService.loadImage(
            id: photoId,
            type: .specialSize(CGSize(width: size, height: size))
        )
    }

}

// MARK: - 분석 속도 측정

/// 사진 한 장의 단계별 소요 시간(초) — 얼굴/동물은 돌린 경우만 값이 있다
private struct PhotoTiming {
    var load: Double = 0
    var label: Double = 0
    var face: Double?
    var animal: Double?
}

#if DEBUG
/// 분석 속도 측정 누적기 — 100장마다 요약 로그. 여러 장이 동시에 돌아서 단계별 시간엔 다른 사진과 자원을 나눈 대기도 섞인다(비율 비교용)
private struct AnalysisTimingLog {
    private let startedAt = Date()
    private var loads: [Double] = []
    private var labels: [Double] = []
    private var faces: [Double] = []
    private var animals: [Double] = []
    private var loadFailures = 0

    mutating func record(_ timing: PhotoTiming, isLoaded: Bool) {
        loads.append(timing.load)
        guard isLoaded else {
            loadFailures += 1
            return
        }
        labels.append(timing.label)
        if let face = timing.face { faces.append(face) }
        if let animal = timing.animal { animals.append(animal) }
    }

    func summary() -> String {
        let count = loads.count
        let elapsed = Date().timeIntervalSince(startedAt)
        let loaded = max(labels.count, 1)
        let sortedLoads = loads.sorted()
        func ms(_ seconds: Double) -> String { String(format: "%.0fms", seconds * 1000) }
        func average(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }
        func percentile(_ p: Double) -> Double { sortedLoads.isEmpty ? 0 : sortedLoads[Int(Double(sortedLoads.count - 1) * p)] }
        return "⏱️ [분석 측정] \(count)장 — 경과 \(String(format: "%.1f", elapsed))초(장당 \(ms(elapsed / Double(max(count, 1)))))"
            + " / 불러오기 평균 \(ms(average(loads))) 중앙 \(ms(percentile(0.5))) 상위10% \(ms(percentile(0.9)))"
            + " / 라벨 평균 \(ms(average(labels)))"
            + " / 얼굴 평균 \(ms(average(faces))) (\(faces.count)장, \(faces.count * 100 / loaded)%)"
            + " / 동물 평균 \(ms(average(animals))) (\(animals.count)장)"
            + " / 불러오기 실패 \(loadFailures)장"
    }
}
#endif
