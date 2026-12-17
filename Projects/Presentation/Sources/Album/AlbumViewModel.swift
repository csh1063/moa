//
//  AlbumViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 12/22/25.
//  Copyright © 2025 sanghyeon. All rights reserved.
//

import Foundation
import Combine
import Domain
import UIKit

enum AlbumViewModelAction {
    case moveDetail(album: Album)
    case more(from: String)
    case pop
    /// 앨범을 길게 눌렀을 때 — 타입별 앨범 메뉴(최소 "앨범 삭제")를 띄운다
    case showAlbumMenu(Album)
    /// "가져온 앨범" 모두보기 화면 우측 상단 "가져오기" 버튼
    case presentLibraryImportPicker
}

struct AlbumSectionsData {
    var items: [AlbumSection: [AlbumType]] = [:]
    var totalCount: Int = 0

    var isEmpty: Bool {
        items.values.allSatisfy { $0.isEmpty }
    }

    var sections: [AlbumSection] {
        AlbumSection.allCases.filter { items[$0]?.isEmpty == false }
    }
}

@MainActor
public final class AlbumViewModel: BaseViewModel {

    enum Input {
        case appear
        case analysis
        case clear
        case selectItem(Album)
        case more(String)
        case permission
        case showAlbumMenu(Album)
        case importLibraryAlbum
    }

    public struct Output {
        let sections: AnyPublisher<AlbumSectionsData, Never>
        let albums: AnyPublisher<[Album], Never>
        let isLoading: AnyPublisher<Bool, Never>
        let permission: AnyPublisher<PhotoPermission, Never>
    }

    @Published private var sections = AlbumSectionsData()
    @Published private var albums: [Album] = []
    /// 섹션 만들기가 비동기라 늦게 끝난 옛 결과가 새 결과를 덮지 않게 순번을 맞춘다
    private var sectionBuildId = 0

    var onAction: ((AlbumViewModelAction) -> Void)?

    let input = PassthroughSubject<Input, Never>()

    private let tabbarViewModel: TabbarViewModel
    private let imageUseCase: PhotoImageUseCase
    private let albumUseCase: AlbumUseCase

    private var cancellables = Set<AnyCancellable>()

    public init(tabbarViewModel: TabbarViewModel,
                imageUseCase: PhotoImageUseCase,
                albumUseCase: AlbumUseCase) {

        self.tabbarViewModel = tabbarViewModel
        self.imageUseCase = imageUseCase
        self.albumUseCase = albumUseCase

        super.init()

        self.bind()

        albumUseCase.albumsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] albums in
                debugLog("📂 albumsPublisher received: \(albums.count)")
                // 다른 화면에서 바뀐 앨범도 반영되게 섹션까지 다시 만든다
                self?.albums = albums
                Task { await self?.buildSections(from: albums) }
            }
            .store(in: &cancellables)
    }

    public func transform() -> Output {
        return Output(
            sections: $sections.eraseToAnyPublisher(),
            albums: $albums.eraseToAnyPublisher(),
            isLoading: $isLoading.eraseToAnyPublisher(),
            permission: tabbarViewModel.transform().permission
        )
    }

    func send(_ input: Input) {
        self.input.send(input)
    }

    private func bind() {
        self.input.sink { [weak self] input in
            guard let self else { return }
            Task { @MainActor in await self.handle(input) }
        }
        .store(in: &cancellables)

        self.tabbarViewModel.transform()
            .isComplete
            .sink { isComplete in
                if isComplete {
                    self.send(.appear)
                }
            }
            .store(in: &cancellables)
    }

    private func handle(_ input: Input) async {
        switch input {
        case .appear:
            self.isLoading = true
            await self.loadAlbums()
            self.isLoading = false
        case .analysis:
            tabbarViewModel.send(.analysis)
        case .clear:
            tabbarViewModel.send(.clear)
        case .selectItem(let album):
            self.onAction?(.moveDetail(album: album))
        case .more(let type):
            self.onAction?(.more(from: type))
        case .permission:
            tabbarViewModel.send(.permission)
        case .showAlbumMenu(let album):
            self.onAction?(.showAlbumMenu(album))
        case .importLibraryAlbum:
            tabbarViewModel.send(.importLibraryAlbum)
        }
    }

    private func loadAlbums() async {
        do {
            let albums = try await self.albumUseCase.fetchAll()
            self.albums = albums

            await self.buildSections(from: albums)
        } catch {
            debugLog("loadAlbums 실패: \(error)")
        }
    }

    private func buildSections(from albums: [Album]) async {
        sectionBuildId += 1
        let buildId = sectionBuildId
        let faceAlbums = albums.filter { AlbumSection.faceSectionFromValues.contains($0.from) && $0.photoCount >= 20 }
        let coverBoxes = (try? await albumUseCase.fetchCoverBoundingBoxes(albumIds: faceAlbums.map(\.id))) ?? [:]
        // 박스를 조회하는 사이 더 새 앨범 목록이 들어왔으면 그쪽 결과를 쓴다
        guard buildId == sectionBuildId else { return }

        var data = AlbumSectionsData()

        data.items[.travel] = albums.filter { $0.from == "travel" }
            .sorted {
                ($0.startDate ?? Date()) > ($1.startDate ?? Date())
            }
            .map {
                .travel(TravelAlbumCellViewModel(album: $0))
            }

        data.items[.date] = albums.filter { $0.from == "date" }
            .sorted { $0.displayName > $1.displayName }
            .map {
                .date(DateAlbumCellViewModel(album: $0))
            }

        data.items[.location] = albums.filter { $0.from == "location" }
            .sorted { $0.photoCount > $1.photoCount }
            .map {                return $0
            }
            .prefix(3)
            .enumerated()
            .map {
                .location(LocationAlbumCellViewModel(album: $1, isMost: $0 == 0))
            }

        // 영상·라이브·연사 앨범은 "컬렉션" 섹션 맨 뒤에 고정
        let categoryAlbums = albums.filter { $0.from == "category" }
            .sorted { $0.photoCount > $1.photoCount }
            .map { AlbumType.category(CategoryAlbumCellViewModel(album: $0)) }
        let mediaAlbums = AlbumSection.mediaAlbumFromValues
            .flatMap { from in albums.filter { $0.from == from } }
            .map { AlbumType.category(CategoryAlbumCellViewModel(album: $0)) }
        data.items[.category] = categoryAlbums + mediaAlbums

        data.items[.face] = faceAlbums
            .sorted { $0.photoCount > $1.photoCount }
            .map { album in
                album.from == "animal"
                    ? .animal(AnimalAlbumCellViewModel(album: album, coverBoundingBox: coverBoxes[album.id]))
                    : .face(FaceAlbumCellViewModel(album: album, coverBoundingBox: coverBoxes[album.id]))
            }

        data.items[.similar] = albums.filter { $0.from == "similar" }
            .sorted { $0.photoCount > $1.photoCount }
            .map {
                .similar(SimilarAlbumCellViewModel(album: $0))
            }

        // 사진첩에서 가져온 앨범 — 메인에는 최대 3개
        data.items[.library] = albums.filter { $0.from == "library" }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(3)
            .map {
                .category(CategoryAlbumCellViewModel(album: $0))
            }

        data.totalCount = albums.count

        self.sections = data
        sectionsPublishedAt = Date()
        #if DEBUG
        Self.startMainStallWatchdog(from: sectionsPublishedAt)
        #endif
        debugLog("🧪 [메인 이미지] 섹션 반영 #\(buildId) — 앨범 \(albums.count)개, 시각 \(String(format: "%.2f", ProcessInfo.processInfo.systemUptime))")
    }

    // 🧪 측정용(메인 이미지 늦게 뜨는 원인) — 결과 받으면 지운다
    #if DEBUG
    private static var watchdogStarted = false
    /// 메인이 0.1초 넘게 막힐 때마다 기록 — 한 번에 길게 막히는지, 잘게 계속 바쁜지 구분용
    private static func startMainStallWatchdog(from start: Date) {
        guard !watchdogStarted else { return }
        watchdogStarted = true
        Thread.detachNewThread {
            var stalls = 0
            var total: TimeInterval = 0
            while Date().timeIntervalSince(start) < 12 {
                let semaphore = DispatchSemaphore(value: 0)
                let pingAt = Date()
                DispatchQueue.main.async { semaphore.signal() }
                semaphore.wait()
                let gap = Date().timeIntervalSince(pingAt)
                if gap > 0.1 {
                    stalls += 1
                    total += gap
                    debugLog("🧪 [메인 이미지] 메인 막힘 \(String(format: "%.2f", gap))초, 시각 \(String(format: "%.2f", ProcessInfo.processInfo.systemUptime))")
                }
                Thread.sleep(forTimeInterval: 0.05)
            }
            debugLog("🧪 [메인 이미지] 감시 끝 — 0.1초 넘게 막힘 \(stalls)번, 합계 \(String(format: "%.2f", total))초")
        }
    }
    #endif
    private var sectionsPublishedAt = Date()
    private func logImage(_ id: String, _ kind: String, requestedAt: Date, deliveredAt: Date) {
        let now = Date()
        debugLog("🧪 [메인 이미지] \(id.prefix(8)) \(kind) 요청→도착 \(String(format: "%.2f", deliveredAt.timeIntervalSince(requestedAt)))초, 도착→메인 \(String(format: "%.2f", now.timeIntervalSince(deliveredAt)))초, 섹션 반영 후 \(String(format: "%.2f", now.timeIntervalSince(sectionsPublishedAt)))초")
    }

    func loadImage(id: String, size: CGSize) async -> UIImage? {
        let requestedAt = Date()
        do {
            guard let cgImage: CGImage = try await imageUseCase.loadImage(
                id: id,
                type: .specialSize(size)
            ).cgImage else {
                return nil
            }
            logImage(id, "크롭용 \(Int(size.width))", requestedAt: requestedAt, deliveredAt: Date())

            return UIImage(cgImage: cgImage)
        } catch {
            debugLog("이미지 로딩 실패: \(error.localizedDescription)")
            return nil
        }
    }

    func loadImageProgressive(id: String, size: CGSize, onImage: @escaping (UIImage?, Bool) -> Void) {
        let requestedAt = Date()
        debugLog("🧪 [메인 이미지] \(id.prefix(8)) 요청, 시각 \(String(format: "%.2f", ProcessInfo.processInfo.systemUptime))")
        Task {
            await imageUseCase.loadImageProgressive(id: id, size: size) { (data: ImageData<CGImage>, isFinal) in
                let image = data.cgImage.map { UIImage(cgImage: $0) }
                let deliveredAt = Date()
                let onMain = Thread.isMainThread
                Task { @MainActor in
                    if !isFinal { debugLog("🧪 [메인 이미지] \(id.prefix(8)) 사진 앱 콜백 스레드: \(onMain ? "메인" : "백그라운드"), 시각 \(String(format: "%.2f", ProcessInfo.processInfo.systemUptime))") }
                    self.logImage(id, isFinal ? "고화질" : "저화질", requestedAt: requestedAt, deliveredAt: deliveredAt)
                    onImage(image, isFinal)
                }
            }
        }
    }
}

extension AlbumViewModel: ImageLoadable {
}
