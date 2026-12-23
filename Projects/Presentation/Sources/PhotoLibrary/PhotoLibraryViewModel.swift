//
//  PhotoLibraryViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 12/22/25.
//  Copyright © 2025 sanghyeon. All rights reserved.
//

import Foundation
import Combine
import Domain
import UIKit

enum PhotoLibraryViewModelAction {
    case selectPhoto(_ photoDetails: [PhotoDetail], index: Int)
}

@MainActor
public final class PhotoLibraryViewModel: BaseViewModel {

    enum Input {
        case appear
        case refresh
        case permission
        case selectItem(id: String)
        /// 뷰어 휴지통 — 사진 앱에서 지우고, 지워지면 onDeleted(뷰어에서 빼기) + 그리드에서도 뺀다
        case deleteFromViewer(id: String, onDeleted: () -> Void)
    }

    public struct Output {
        let photos: AnyPublisher<[PhotoHeader: [PhotoCellItemViewModel]], Never>
        let totalCount: AnyPublisher<Int, Never>
        let isLoading: AnyPublisher<Bool, Never>
        let errorMessage: AnyPublisher<String?, Never>
        let photoPermission: AnyPublisher<PhotoPermission, Never>
    }

    // 내부 상태값
    @Published private var photos: [PhotoHeader: [PhotoCellItemViewModel]] = [:]
    @Published private var totalCount: Int = 0
    @Published private var hasNext: Bool = false
    @Published private var errorMessage: String?

    private var photoDetails: [PhotoDetail] = []
    /// 마지막으로 읽은 사진첩 — 지운 사진을 빼고 다시 그릴 때 다시 읽지 않으려고 들고 있는다
    private var libraryPhotos: [PhotoInAlbum] = []
    private var isRefresh: Bool = false
    /// 미분석 표시를 뒤에서 채우는 작업 — 새로 불러오면 이전 것은 멈춘다(오래된 결과가 새 목록을 덮지 않게)
    private var markTask: Task<Void, Never>?
    /// 첫 화면에 그리기 전에 미분석 표시를 확인할 장수 — 나머지는 뒤에서 markChunkSize씩 채운다
    private static let firstMarkCount = 300
    /// 뒤에서 미분석 표시를 한 번에 확인할 장수
    private static let markChunkSize = 1000

    private let input = PassthroughSubject<Input, Never>()

    private let tabbarViewModel: TabbarViewModel
    private let useCase: PhotoLibraryUseCase
    private let imageUseCase: PhotoImageUseCase
    private var cancellables = Set<AnyCancellable>()

    var onAction: ((PhotoLibraryViewModelAction) -> Void)?

    public init(tabbarViewModel: TabbarViewModel,
                useCase: PhotoLibraryUseCase,
                imageUseCase: PhotoImageUseCase) {
        self.tabbarViewModel = tabbarViewModel
        self.useCase = useCase
        self.imageUseCase = imageUseCase

        super.init()

        var items = [PhotoCellItemViewModel]()

        for i in 0..<20 {
            items.append(PhotoCellItemViewModel(localIdentifier: "\(i)"))
        }

        self.photos = [PhotoHeader(title: "-", count: 0): items]

        self.bind()
    }

    public func transform() -> Output {
        return Output(
            photos: $photos.eraseToAnyPublisher(),
            totalCount: $totalCount.eraseToAnyPublisher(),
            isLoading: $isLoading.eraseToAnyPublisher(),
            errorMessage: $errorMessage.eraseToAnyPublisher(),
            photoPermission: tabbarViewModel.transform().permission
        )
    }

    func send(_ input: Input) {
        self.input.send(input)
    }

    func loadImage(id: String, size: CGSize) async -> UIImage? {
        do {
            guard let cgImage: CGImage = try await imageUseCase.loadImage(
                id: id,
                type: .specialSize(size)
            ).cgImage else {
                return nil
            }

            return UIImage(cgImage: cgImage)
        } catch {
            debugLog("이미지 로딩 실패: \(error.localizedDescription)")
            return nil
        }
    }

    func loadImageProgressive(id: String, size: CGSize, onImage: @escaping (UIImage?, Bool) -> Void) {
        Task {
            await imageUseCase.loadImageProgressive(id: id, size: size) { (data: ImageData<CGImage>, isFinal) in
                let image = data.cgImage.map { UIImage(cgImage: $0) }
                Task { @MainActor in onImage(image, isFinal) }
            }
        }
    }

    private func bind() {
        self.input.sink { [weak self] input in
            guard let self else { return }
            Task { @MainActor in await self.handle(input) }
        }
        .store(in: &cancellables)
    }

    private func handle(_ input: Input) async {

        switch input {
        case .appear:
            await self.loadPhoto()
        case .refresh:
            self.isRefresh = true
            await self.loadPhoto()
        case .permission:
            tabbarViewModel.send(.permission)
        case .selectItem(let id):
            if let index = self.photoDetails.firstIndex(where: {$0.id == id}) {
                self.onAction?(.selectPhoto(self.photoDetails, index: index))
            }
        case .deleteFromViewer(let id, let onDeleted):
            showDeleteAlert(id: id, onDeleted: onDeleted)
        }
    }

    /// 분석한 사진이면 모아 앨범에서도 빠진다는 걸 같이 알린다
    private func showDeleteAlert(id: String, onDeleted: @escaping () -> Void) {
        let isAnalyzed = libraryPhotos.first { $0.localIdentifier == id }.map { !$0.isUnanalysis && !$0.isVideo } ?? false
        let message = isAnalyzed
            ? String(localized: "애플 사진 앱에서 삭제할까요?\n모아 앨범에서도 모두 빠져요", bundle: .module)
            : String(localized: "애플 사진 앱에서 삭제할까요?", bundle: .module)
        showAlert(
            title: String(localized: "사진 삭제", bundle: .module),
            message: message,
            buttons: [
                AlertButtonConfig(title: String(localized: "취소", bundle: .module), style: .cancel, action: nil),
                AlertButtonConfig(title: String(localized: "애플 사진 앱에서 삭제", bundle: .module), style: .destructive) { [weak self] in
                    Task { await self?.delete(id: id, onDeleted: onDeleted) }
                }
            ]
        )
    }

    private func delete(id: String, onDeleted: () -> Void) async {
        do {
            try await useCase.deletePhotos(ids: [id])
        } catch {
            // 사진 앱 확인창에서 취소한 경우도 여기로 온다 — 아무것도 안 바뀐다
            return
        }
        onDeleted()
        libraryPhotos.removeAll { $0.localIdentifier == id }
        totalCount = max(0, totalCount - 1)
        publish(libraryPhotos)
    }

    private func loadPhoto() async {
        defer {
            if isRefresh {
                self.isLoading = false
            }

            self.isRefresh = false
        }
        do {
            if isRefresh {
                self.isLoading = true
            }
            markTask?.cancel()
            let photoList = try await self.useCase.fetchPhoto()
            var photos = photoList.photos
            // 새로고침이면 확인 끝나기 전까지 이전 표시를 그대로 둔다 — 안 그러면 뒤쪽 미분석 표시가 잠깐 사라진다
            let previousMarks = Dictionary(libraryPhotos.map { ($0.localIdentifier, $0.isUnanalysis) }, uniquingKeysWith: { first, _ in first })
            for index in photos.indices {
                photos[index].isUnanalysis = previousMarks[photos[index].localIdentifier] ?? false
            }
            let firstChunk = Array(photos.prefix(Self.firstMarkCount))
            let firstUnanalyzed = try await useCase.unanalyzedIds(among: firstChunk)
            for index in firstChunk.indices {
                photos[index].isUnanalysis = firstUnanalyzed.contains(photos[index].localIdentifier)
            }
            self.libraryPhotos = photos
            self.totalCount = photoList.totalCount
            publish(photos)
            markRemaining(Array(photos.dropFirst(Self.firstMarkCount)))
            self.hasNext = photoList.hasNext
        } catch {

        }
    }

    /// 첫 묶음 뒤의 미분석 표시를 나눠 확인해서 끝나면 한 번에 반영 — 묶음마다 다시 그리면 1만 칸을 여러 번 다시 그린다
    private func markRemaining(_ rest: [PhotoInAlbum]) {
        guard !rest.isEmpty else { return }
        markTask = Task { [weak self] in
            var unanalyzed = Set<String>()
            var start = 0
            while start < rest.count {
                let chunk = Array(rest[start..<min(start + Self.markChunkSize, rest.count)])
                guard let ids = try? await self?.useCase.unanalyzedIds(among: chunk), !Task.isCancelled else { return }
                unanalyzed.formUnion(ids)
                start += Self.markChunkSize
            }
            guard let self, !Task.isCancelled else { return }
            // 그사이 지운 사진이 있을 수 있어서 목록을 바꾸지 않고 표시만 고친다 — 확인한 사진은 분석/미분석 둘 다 새 값으로
            let checkedIds = Set(rest.map(\.localIdentifier))
            var changed = false
            for index in libraryPhotos.indices where checkedIds.contains(libraryPhotos[index].localIdentifier) {
                let isUnanalysis = unanalyzed.contains(libraryPhotos[index].localIdentifier)
                if libraryPhotos[index].isUnanalysis != isUnanalysis {
                    libraryPhotos[index].isUnanalysis = isUnanalysis
                    changed = true
                }
            }
            if changed { publish(libraryPhotos) }
        }
    }

    /// 월별로 묶어 그리드에 반영 — 처음 읽을 때와 사진을 지운 뒤 같이 쓴다
    private func publish(_ libraryPhotos: [PhotoInAlbum]) {
        self.photoDetails = libraryPhotos.map {
            PhotoDetail(id: $0.localIdentifier, createdDate: $0.createdDate, photo: $0.photo, mediaKind: $0.mediaKind)
        }
        let formatter = DateFormatter()
        formatter.dateFormat = String(localized: "yyyy년 MM월", bundle: .module)
        formatter.locale = Locale(identifier: "ko_KR")
        let grouped = Dictionary(grouping: libraryPhotos) { photo in
            photo.createdDate.map { formatter.string(from: $0) } ?? String(localized: "날짜 없음", bundle: .module)
        }
        self.photos = Dictionary(uniqueKeysWithValues: grouped.map { key, values in
            (
                PhotoHeader(title: key, count: values.count),
                values.map {
                    PhotoCellItemViewModel(
                        localIdentifier: $0.localIdentifier,
                        isUnanalysis: $0.isUnanalysis,
                        mediaKind: $0.mediaKind
                    )
                }
            )
        })
    }
}

extension PhotoLibraryViewModel: ImageLoadable { }
