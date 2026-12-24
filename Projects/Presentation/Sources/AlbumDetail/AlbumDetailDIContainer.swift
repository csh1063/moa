//
//  AlbumDetailDIContainer.swift
//  Presentation
//
//  Created by sanghyeon on 3/28/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Domain

@MainActor
public final class AlbumDetailDIContainer {

    private let photoLibraryRepository: PhotoLibraryRepository
    private let albumDataRepository: AlbumDataRepository
    private let labelRepository: PhotoLabelDataRepository
    private let faceClusterRepository: FaceClusterRepository
    private let animalClusterRepository: AnimalClusterRepository
    private let photoDataRepository: PhotoDataRepository
    private let travelRepository: TravelDetectionRepository

    private let source: AlbumDetailSource
    private let isSelectMode: Bool

    public init(source: AlbumDetailSource,
                photoLibraryRepository: PhotoLibraryRepository,
                albumDataRepository: AlbumDataRepository,
                labelRepository: PhotoLabelDataRepository,
                faceClusterRepository: FaceClusterRepository,
                animalClusterRepository: AnimalClusterRepository,
                photoDataRepository: PhotoDataRepository,
                travelRepository: TravelDetectionRepository,
                isSelectMode: Bool) {
        self.source = source
        self.photoLibraryRepository = photoLibraryRepository
        self.albumDataRepository = albumDataRepository
        self.labelRepository = labelRepository
        self.faceClusterRepository = faceClusterRepository
        self.animalClusterRepository = animalClusterRepository
        self.photoDataRepository = photoDataRepository
        self.travelRepository = travelRepository
        self.isSelectMode = isSelectMode
    }

    func makeAlbumDetailViewModel() -> AlbumDetailViewModel {

        let imageUseCase = DefaultPhotoImageUseCase(
            repository: photoLibraryRepository
        )

        return AlbumDetailViewModel(source: source,
                                    imageUseCase: imageUseCase,
                                    detailUseCase: makeAlbumDetailUseCase(),
                                    startInSelectionMode: isSelectMode)
    }

    /// 분류순 "더보기" 화면용 — sourceAlbumId는 삭제/제외가 반영될 실제 여행 앨범
    func makeAlbumDetailViewModel(filteredTitle: String, photos: [Photo], sourceAlbumId: UUID) -> AlbumDetailViewModel {
        let imageUseCase = DefaultPhotoImageUseCase(
            repository: photoLibraryRepository
        )

        return AlbumDetailViewModel(source: .filtered(title: filteredTitle, photos: photos, sourceAlbumId: sourceAlbumId),
                                    imageUseCase: imageUseCase,
                                    detailUseCase: makeAlbumDetailUseCase())
    }

    func makeImageUseCase() -> PhotoImageUseCase {
        DefaultPhotoImageUseCase(repository: photoLibraryRepository)
    }

    func makeAlbumUseCase() -> AlbumUseCase {
        DefaultAlbumUseCase(
            albumRepository: albumDataRepository,
            faceClusterRepository: faceClusterRepository,
            animalClusterRepository: animalClusterRepository
        )
    }

    func makeAlbumDetailUseCase() -> AlbumDetailUseCase {
        DefaultAlbumDetailUseCase(
            repository: albumDataRepository,
            libraryRepository: photoLibraryRepository,
            faceClusterRepository: faceClusterRepository,
            animalClusterRepository: animalClusterRepository,
            photoDataRepository: photoDataRepository,
            travelRepository: travelRepository
        )
    }

    func makeImageViewerViewModel(photoDetails: [PhotoDetail], index: Int,
                                  isSelectionMode: Bool = false,
                                  selectedIdentifiers: Set<String> = [],
                                  canDelete: Bool = false) -> ImageViewerViewModel {

        let imageUseCase = DefaultImageViewerUseCase(
            repository: photoLibraryRepository,
            labelRepository: labelRepository,
            dataRepository: photoDataRepository
        )

        return ImageViewerViewModel(photoDetails: photoDetails,
                                    initialIndex: index,
                                    imageUseCase: imageUseCase,
                                    isSelectionMode: isSelectionMode,
                                    selectedIdentifiers: selectedIdentifiers,
                                    canDelete: canDelete)
    }
}
