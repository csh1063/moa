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
    private let batchSize: Int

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
        batchSize: Int = 20
    ) {
        self.analysisService = analysisService
        self.libraryService = libraryService
        self.geocoderService = geocoderService
        self.networkService = networkService
        self.faceEmbeddingService = faceEmbeddingService
        self.animalEmbeddingService = animalEmbeddingService
        self.batchSize = batchSize
    }

    // MARK: - Public
    /// 여러 사진 배치 분석 → 진행률 스트림 반환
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
                    let batches = photos.chunked(into: batchSize)

                    for batch in batches {
                        try Task.checkCancellation()
                        try await withThrowingTaskGroup(of: (Photo, [PhotoLabel]).self) { group in
                            for photo in batch {
                                group.addTask {
                                    let photoId = photo.asset.localIdentifier
                                    let (year, month): (String?, String?) = {
                                        guard let date = photo.asset.creationDate else { return (nil, nil) }
                                        let components = Calendar.current.dateComponents([.year, .month], from: date)
                                        return (components.year.map { String($0) }, components.month.map { String($0) })
                                    }()

                                    let labels: [PhotoLabel]
                                    let embedding: [FaceEmbedding]
                                    let animalEmbedding: [AnimalEmbedding]
                                    if let image = try? await self.loadImage(photoId: photoId) {

                                        labels = try await self.analysisService.analyze(image: image)

                                        if labels.contains(where: { $0.name == "has_people" || $0.name == "people" || $0.name == "many_people" }) {
                                            if labels.contains(where: { $0.name ==  "sunglasses" || $0.name == "goggles" }) {
                                                embedding = await self.faceEmbeddingService.extractEmbeddings(from: image, hasGlass: true)
                                            } else {
                                                embedding = await self.faceEmbeddingService.extractEmbeddings(from: image)
                                            }
                                        } else {
                                            embedding = []
                                        }

                                        if labels.contains(where: { self.animalGateTags.contains($0.name) }) {
                                            animalEmbedding = await self.animalEmbeddingService.extractEmbeddings(from: image)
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

                                    return (newPhoto, labels)
                                }
                            }

                            for try await (photo, _) in group {
                                completed += 1
                                let progress = Double(Double(completed)/Double(total))
                                continuation.yield(
                                    ProgressAnalysis(
                                        photo: photo,
                                        state: progress == 1 ? .completed:.progress(progress)
                                    )
                                )
                            }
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
        return try await self.analysisService.analyze(image: cgImage)
    }

    // MARK: - Private
    private func loadImage(photoId: String, size: CGFloat = 2048) async throws -> CGImage? {
        try await libraryService.loadImage(
            id: photoId,
            type: .specialSize(CGSize(width: size, height: size))
        )
    }

}

// MARK: - Array Extension

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
