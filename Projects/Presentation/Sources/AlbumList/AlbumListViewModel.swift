//
//  AlbumListViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 6/19/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Domain
import Combine
import UIKit

struct AlbumListData {
    let type: String
    var albums: [AlbumType] = []
}

@MainActor
final class AlbumListViewModel: BaseViewModel {

    enum Input {
        case appear
        case selectItem(Album)
        case dismiss
        case showAlbumMenu(Album)
        case confirmDeleteAlbums([Album])
        case importLibraryAlbum
    }

    struct Output {
        let albumData: AnyPublisher<AlbumListData, Never>
        let isLoading: AnyPublisher<Bool, Never>
    }

//    @Published private var albums: [Album] = []
    @Published private var albumData: AlbumListData
    /// 처음 한 번만 true — 이후 다시 불러올 때는 기존 목록을 그대로 보여준다
    @Published private var isFirstLoading = true

    let input = PassthroughSubject<Input, Never>()
    var onAction: ((AlbumViewModelAction) -> Void)?

    let from: String
    private let imageUseCase: PhotoImageUseCase
    private let albumUseCase: AlbumUseCase

    private var cancellables = Set<AnyCancellable>()

    init(from: String,
         imageUseCase: PhotoImageUseCase,
         albumUseCase: AlbumUseCase) {

        self.from = from
        self.imageUseCase = imageUseCase
        self.albumUseCase = albumUseCase

        self.albumData = AlbumListData(type: from)

        super.init()

        self.bind()

        // 길게 누르기 메뉴의 변경도 반영되게 앨범 목록을 구독한다
        albumUseCase.albumsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { await self?.loadAlbumFrom() }
            }
            .store(in: &cancellables)
    }

    func transform() -> Output {
        Output(albumData: $albumData.eraseToAnyPublisher(),
               isLoading: $isFirstLoading.removeDuplicates().eraseToAnyPublisher())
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
    }

    private func handle(_ input: Input) async {
        switch input {
        case .appear:
            await self.loadAlbumFrom()
        case .selectItem(let album):
            self.onAction?(.moveDetail(album: album))
        case .dismiss:
            self.onAction?(.pop)
        case .showAlbumMenu(let album):
            self.onAction?(.showAlbumMenu(album))
        case .confirmDeleteAlbums(let albums):
            confirmDeleteAlbums(albums)
        case .importLibraryAlbum:
            onAction?(.presentLibraryImportPicker)
        }
    }

    private func confirmDeleteAlbums(_ albums: [Album]) {
        let message = albums.count > 1
            ? String(localized: "선택한 \(albums.count)개 앨범을 삭제할까요?\n사진은 삭제하지 않아요", bundle: .module)
            : String(localized: "앨범을 삭제 할까요?\n사진은 삭제하지 않아요", bundle: .module)
        showAlert(
            title: String(localized: "앨범 삭제", bundle: .module),
            message: message,
            buttons: [
                AlertButtonConfig(title: String(localized: "취소", bundle: .module), style: .default, action: {}),
                AlertButtonConfig(title: String(localized: "삭제", bundle: .module), style: .destructive) { [weak self] in
                    Task { await self?.deleteAlbums(albums) }
                }
            ]
        )
    }

    private func deleteAlbums(_ albums: [Album]) async {
        for album in albums {
            do {
                try await albumUseCase.deleteAlbum(album)
            } catch {
                debugLog("앨범 삭제 실패: \(error)")
            }
        }
        await loadAlbumFrom()
    }

    private func loadAlbumFrom() async {
        defer { isFirstLoading = false }
        do {
            // "인물" 섹션은 얼굴+동물 두 from을 합쳐서 보여주므로, 홈 화면과 동일하게 둘 다 가져온다
            let albums: [Album]
            if from == "face" {
                let faceAlbums = try await self.albumUseCase.fetchAll(from: "face")
                let animalAlbums = try await self.albumUseCase.fetchAll(from: "animal")
                albums = faceAlbums + animalAlbums
            } else {
                albums = try await self.albumUseCase.fetchAll(from: self.from)
            }
            let faceIds = albums.filter { AlbumSection.faceSectionFromValues.contains($0.from) }.map(\.id)
            let coverBoxes = (try? await self.albumUseCase.fetchCoverBoundingBoxes(albumIds: faceIds)) ?? [:]
            self.buildSections(from: albums, coverBoxes: coverBoxes)
        } catch {
            debugLog("loadAlbumFrom 실패: \(error)")
        }
    }

    private func buildSections(from albums: [Album], coverBoxes: [UUID: CGRect]) {

        var list = [AlbumType]()
        switch from {
        case "travel":
            list = albums.filter { $0.from == "travel" }
                .sorted {
                    ($0.startDate ?? Date()) > ($1.startDate ?? Date())
                }
                .map {
                    .travel(TravelAlbumCellViewModel(album: $0))
                }

        case "location":
            list = albums.filter { $0.from == "location" }
                .sorted { $0.photoCount > $1.photoCount }
//                .map {
//                    return $0
//                }
                .enumerated()
                .map {
                    .location(LocationAlbumCellViewModel(album: $1, isMost: $0 == 0))
                }
        case "similar":
            list = albums.filter { $0.from == "similar" }
                .sorted { $0.photoCount > $1.photoCount }
                .map {
                    .similar(SimilarAlbumCellViewModel(album: $0))
                }
        case "face":
            list = albums.filter { AlbumSection.faceSectionFromValues.contains($0.from) }
                .sorted { $0.photoCount > $1.photoCount }
                .map { album in
                    album.from == "animal"
                        ? .animal(AnimalAlbumCellViewModel(album: album, coverBoundingBox: coverBoxes[album.id]))
                        : .face(FaceAlbumCellViewModel(album: album, coverBoundingBox: coverBoxes[album.id]))
                }
        case "library":
            list = albums.filter { $0.from == "library" }
                .sorted { $0.createdAt > $1.createdAt }
                .map {
                    .category(CategoryAlbumCellViewModel(album: $0))
                }
        default: list = []
        }
//        data.items[.date] = []//albums.filter { $0.from == "date" }
////            .sorted { $0.displayName > $1.displayName }
////            .map {
////                .date(DateAlbumCellViewModel(album: $0, imageLoader: self))
////            }
//        
//        data.items[.location] = albums.filter { $0.from == "location" }
//            .sorted { $0.photoCount > $1.photoCount }
//            .map {
//                return $0
//            }
//            .prefix(3)
//            .enumerated()
//            .map {
//                .location(LocationAlbumCellViewModel(album: $1, imageLoader: self, isMost: $0 == 0))
//            }
//        
//        data.items[.category] = albums.filter { $0.from == "category" }
//            .sorted { $0.photoCount > $1.photoCount }
//            .map {
//                .category(CategoryAlbumCellViewModel(album: $0, imageLoader: self))
//            }
//        
//        data.items[.face] = albums.filter { $0.from == "face" }
//            .sorted { $0.photoCount > $1.photoCount }
//            .map {
//                .face(FaceCellViewModel(album: $0, imageLoader: self))
//            }
//        
//        data.totalCount = albums.count
        self.albumData = AlbumListData(type: from, albums: list)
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
}

extension AlbumListViewModel: ImageLoadable {

}
