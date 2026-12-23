//
//  ImageViewerViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 5/7/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import AVFoundation
import Photos
import Combine
import Domain

enum ImageViewerViewModelAction {
    case pageChanged(String)
    case selectionChanged(Set<String>)
    /// 휴지통을 눌렀을 때 — 무엇을 어떻게 지울지(알림·앨범 정리)는 뷰어를 연 화면이 정하고, 지워지면 .photoDeleted로 알려준다
    case deleteRequested(String)
}

final class ImageViewerViewModel: BaseViewModel {

    enum Input {
        case appear
        case pageChanged(Int)
        case toggleSelection(id: String)
        case requestDelete
        /// 연 화면에서 실제로 지운 뒤 — 뷰어 목록에서 빼고 옆 사진으로 넘어간다
        case photoDeleted(id: String)
    }

    struct Output {
        let currentPhoto: AnyPublisher<PhotoDetail?, Never>
        let selectedIdentifiers: AnyPublisher<Set<String>, Never>
        /// 모르던 종류를 사진 앱에서 다 읽었을 때 — 보이는 셀에 라이브를 붙인다
        let mediaKindsResolved: AnyPublisher<Void, Never>
        /// 지금 사진이 연사면 묶음 장수, 아니면 0 — 구석 버튼 표시용
        let burstFrameCount: AnyPublisher<Int, Never>
        /// 목록에서 빠진 사진의 위치 — 남은 사진이 없으면 nil(뷰어를 닫는다)
        let photoRemoved: AnyPublisher<Int?, Never>
    }

    // MARK: - Properties

    @Published var currentIndex: Int
    @Published private var currentPhoto: PhotoDetail?
    @Published private(set) var selectedIdentifiers: Set<String>

    private(set) var photoDetails: [PhotoDetail]
    let isSelectionMode: Bool
    /// 휴지통 버튼 — 삭제를 처리해 줄 화면에서 열었을 때만(선택 모드·연사 묶음 뷰어는 없음)
    let canDelete: Bool
    private let photoRemovedSubject = PassthroughSubject<Int?, Never>()
    /// 연사 묶음 뷰어처럼 아래에 미리보기 띠를 둘지
    let showsThumbnailStrip: Bool
    /// 넘겨받을 때 종류를 모르던 사진(DB 사진)은 화면에 들어온 뒤 사진 앱에 한 번에 물어 채운다
    private var mediaKinds: [String: PhotoMediaKind]
    private let mediaKindsResolvedSubject = PassthroughSubject<Void, Never>()
    /// 지금 사진의 연사 묶음 — 사진을 넘길 때마다 다시 읽는다
    @Published private var burstFrames: [PhotoInAlbum] = []

    let input = PassthroughSubject<Input, Never>()
    var onAction: ((ImageViewerViewModelAction) -> Void)?

    // 원본 해상도라 장당 수십 MB — 무제한으로 쌓으면 수십 장 넘길 때 메모리로 앱이 죽는다. 앞뒤 몇 장만 유지
    private let imageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 5
        return cache
    }()
    private let imageUseCase: ImageViewerUseCase
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init

    init(photoDetails: [PhotoDetail],
         initialIndex: Int,
         imageUseCase: ImageViewerUseCase,
         isSelectionMode: Bool = false,
         selectedIdentifiers: Set<String> = [],
         showsThumbnailStrip: Bool = false,
         canDelete: Bool = false) {
        self.photoDetails = photoDetails
        self.imageUseCase = imageUseCase
        self.currentIndex = initialIndex
        self.isSelectionMode = isSelectionMode
        self.showsThumbnailStrip = showsThumbnailStrip
        self.canDelete = canDelete && !isSelectionMode
        self.selectedIdentifiers = selectedIdentifiers
        self.mediaKinds = photoDetails.reduce(into: [:]) { kinds, detail in
            if let kind = detail.mediaKind { kinds[detail.id] = kind }
        }
        super.init()
        bind()
    }

    // MARK: - Transform

    func transform() -> Output {
        Output(
            currentPhoto: $currentPhoto.eraseToAnyPublisher(),
            selectedIdentifiers: $selectedIdentifiers.eraseToAnyPublisher(),
            mediaKindsResolved: mediaKindsResolvedSubject.eraseToAnyPublisher(),
            burstFrameCount: $burstFrames.map(\.count).removeDuplicates().eraseToAnyPublisher(),
            photoRemoved: photoRemovedSubject.eraseToAnyPublisher()
        )
    }

    func send(_ input: Input) {
        self.input.send(input)
    }

    // MARK: - Image Loading

    func loadImage(for index: Int, size: CGSize) async -> UIImage? {
        let id = photoDetails[index].id
        return await loadImage(id: id, size: size)
    }

    func loadImage(id: String, size: CGSize) async -> UIImage? {
        if let cached = imageCache.object(forKey: id as NSString) { return cached }
        do {
            guard let cgImage: CGImage = try await imageUseCase.loadImage(id: id, type: .maxSize).cgImage else { return nil }
            let image = UIImage(cgImage: cgImage)
            imageCache.setObject(image, forKey: id as NSString)
            return image
        } catch {
            return nil
        }
    }

    func loadImageProgressive(id: String, size: CGSize, onImage: @escaping (UIImage?, Bool) -> Void) {
        loadViewerImage(id: id, size: size, onImage: onImage)
    }

    /// 화면 크기 저화질 먼저, 그다음 최대 해상도 — 캐시에는 고화질만 남긴다
    /// 돌려준 작업을 취소하면 아직 시작 안 한 최대 해상도는 건너뛴다(미리보기 띠로 빠르게 훑을 때 지나간 사진 원본까지 불러오지 않게)
    @discardableResult
    func loadViewerImage(id: String, size: CGSize, onImage: @escaping (UIImage?, Bool) -> Void) -> Task<Void, Never>? {
        if let cached = imageCache.object(forKey: id as NSString) {
            onImage(cached, true)
            return nil
        }

        // Task가 self를 잡지 않게 필요한 것만 꺼내둔다 — 뷰어를 닫으면 로딩 중이어도 뷰모델이 바로 해제된다
        let imageUseCase = imageUseCase
        let imageCache = imageCache
        return Task {
            await imageUseCase.loadImageProgressive(id: id, size: size) { (data: ImageData<CGImage>, _) in
                let image = data.cgImage.map { UIImage(cgImage: $0) }
                Task { @MainActor in
                    // 고화질이 먼저 왔으면 저화질로 덮지 않는다
                    guard imageCache.object(forKey: id as NSString) == nil else { return }
                    onImage(image, false)
                }
            }

            guard !Task.isCancelled else { return }
            do {
                guard let cgImage: CGImage = try await imageUseCase.loadImage(id: id, type: .maxSize).cgImage else { return }
                let image = UIImage(cgImage: cgImage)
                await MainActor.run {
                    imageCache.setObject(image, forKey: id as NSString)
                    onImage(image, true)
                }
            } catch {
                // 실패해도 이미 화면엔 저화질이 떠 있으니 조용히 무시
            }
        }
    }

    /// 미리보기 띠 전용 — 작은 크기만 불러오고, 원본 캐시(앞뒤 몇 장)는 건드리지 않는다
    func loadThumbnail(id: String, size: CGSize, onImage: @escaping (UIImage?) -> Void) {
        let imageUseCase = imageUseCase
        Task {
            await imageUseCase.loadImageProgressive(id: id, size: size) { (data: ImageData<CGImage>, _) in
                let image = data.cgImage.map { UIImage(cgImage: $0) }
                Task { @MainActor in onImage(image) }
            }
        }
    }

    /// 영상 셀 전용 — 매번 새 AVPlayerItem을 만들어야 재생 위치가 꼬이지 않아서 캐시하지 않는다
    func loadVideoPlayerItem(id: String) async -> AVPlayerItem? {
        try? await imageUseCase.loadVideoAsset(id: id)
    }

    func mediaKind(at index: Int) -> PhotoMediaKind? {
        mediaKinds[photoDetails[index].id]
    }

    /// 라이브 셀 전용 — 라이브가 아니거나 못 불러오면 nil(정지 사진으로 그대로 보인다)
    func loadLivePhoto(id: String) async -> PHLivePhoto? {
        try? await imageUseCase.loadLivePhoto(id: id)
    }

    /// 연사 묶음을 넘겨 보는 뷰어 — 같은 뷰어를 그대로 쓰고, 사진만 묶음 전체로 바꾼다
    func makeBurstViewerViewModel() -> ImageViewerViewModel? {
        guard !burstFrames.isEmpty else { return nil }
        let currentId = photoDetails[currentIndex].id
        // 대표 외 사진은 분석 정보가 없다 — 같은 순간·같은 장소라 대표 사진 정보(위치)를 같이 보여준다
        let representativePhoto = currentPhoto?.id == currentId ? currentPhoto?.photo : nil
        // 종류를 .photo로 고정해 묶음 뷰어 안에서 연사 버튼이 다시 뜨지 않게 한다
        let details = burstFrames.map {
            PhotoDetail(id: $0.localIdentifier, createdDate: $0.createdDate, photo: representativePhoto, mediaKind: .photo)
        }
        let burstViewModel = ImageViewerViewModel(photoDetails: details,
                                                  initialIndex: burstFrames.firstIndex { $0.localIdentifier == currentId } ?? 0,
                                                  imageUseCase: imageUseCase,
                                                  showsThumbnailStrip: true)
        // 보던 원본을 넘겨 줘서 전환이 끝났을 때 로딩 없이 바로 같은 사진이 보이게 한다
        if let image = imageCache.object(forKey: currentId as NSString) {
            burstViewModel.imageCache.setObject(image, forKey: currentId as NSString)
        }
        return burstViewModel
    }

    // MARK: - Private

    private func updateBurstFrames(index: Int) async {
        let id = photoDetails[index].id
        // 다른 연사로 넘어갔을 때 지난 묶음 버튼이 눌리지 않게 먼저 비운다
        burstFrames = []
        guard mediaKinds[id] == .burst else { return }
        let frames = (try? await imageUseCase.fetchBurstFrames(of: id)) ?? []
        // 빠르게 넘기는 중이면 지난 사진 결과는 버린다
        guard currentIndex == index else { return }
        burstFrames = frames
    }

    private func resolveUnknownMediaKinds() async {
        let unknownIds = photoDetails.filter { mediaKinds[$0.id] == nil }.map(\.id)
        guard !unknownIds.isEmpty, let kinds = try? await imageUseCase.fetchMediaKinds(ids: unknownIds) else { return }
        mediaKinds.merge(kinds) { _, new in new }
        mediaKindsResolvedSubject.send(())
    }

    private func bind() {
        input.sink { [weak self] input in
            guard let self else { return }
            Task { @MainActor in await self.handle(input) }
        }
        .store(in: &cancellables)
    }

    private func handle(_ input: Input) async {
        switch input {
        case .appear:
            await setCurrentPhoto(index: currentIndex, isAction: false)
            await resolveUnknownMediaKinds()
            await updateBurstFrames(index: currentIndex)
        case .pageChanged(let index):
            await setCurrentPhoto(index: index)
            await updateBurstFrames(index: index)

        case .toggleSelection(let id):
            if selectedIdentifiers.contains(id) {
                selectedIdentifiers.remove(id)
            } else {
                selectedIdentifiers.insert(id)
            }
            onAction?(.selectionChanged(selectedIdentifiers))

        case .requestDelete:
            guard canDelete, photoDetails.indices.contains(currentIndex) else { return }
            onAction?(.deleteRequested(photoDetails[currentIndex].id))

        case .photoDeleted(let id):
            guard let index = photoDetails.firstIndex(where: { $0.id == id }) else { return }
            photoDetails.remove(at: index)
            mediaKinds[id] = nil
            imageCache.removeObject(forKey: id as NSString)
            guard !photoDetails.isEmpty else {
                photoRemovedSubject.send(nil)
                return
            }
            // 지운 자리에 다음 사진이 온다 — 마지막이었으면 이전 사진
            if index < currentIndex || currentIndex >= photoDetails.count {
                currentIndex -= 1
            }
            photoRemovedSubject.send(index)
            await setCurrentPhoto(index: currentIndex)
            await updateBurstFrames(index: currentIndex)
        }
    }

    private func setCurrentPhoto(index: Int, isAction: Bool = true) async {
        currentIndex = index
        var detail = photoDetails[index]
        // 사진첩 탭은 가볍게 id만 읽어서 사진 정보 없이 넘어온다 — 보고 있는 사진 것만 불러온다
        if detail.photo == nil {
            detail.photo = try? await imageUseCase.getAnalyzedPhoto(by: detail.id)
            // 빠르게 넘기는 중이면 지난 사진 결과는 버린다
            guard currentIndex == index else { return }
        }
        currentPhoto = detail
        if isAction {
            onAction?(.pageChanged(detail.id))
        }
    }

}

extension ImageViewerViewModel: ImageLoadable {}
