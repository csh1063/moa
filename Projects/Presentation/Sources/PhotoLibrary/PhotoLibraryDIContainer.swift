//
//  PhotoLibraryDIContainer.swift
//  Presentation
//
//  Created by sanghyeon on 1/5/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Domain

@MainActor
public final class PhotoLibraryDIContainer {

    private let photoLibraryRepository: PhotoLibraryRepository
    private let photoDataRepository: PhotoDataRepository
    private let labelDataRepository: PhotoLabelDataRepository
    private let albumDataRepository: AlbumDataRepository

    public init(photoLibraryRepository: PhotoLibraryRepository,
                photoDataRepository: PhotoDataRepository,
                labelDataRepository: PhotoLabelDataRepository,
                albumDataRepository: AlbumDataRepository) {
        self.photoLibraryRepository = photoLibraryRepository
        self.photoDataRepository = photoDataRepository
        self.labelDataRepository = labelDataRepository
        self.albumDataRepository = albumDataRepository
    }

    func makePhotoLibraryViewModel(tabbarViewModel: TabbarViewModel) -> PhotoLibraryViewModel {
        let useCase = DefaultPhotoLibraryUseCase(
            repository: photoLibraryRepository,
            dataRepository: photoDataRepository,
            albumDataRepository: albumDataRepository
        )
        let imageUseCase = DefaultPhotoImageUseCase(
            repository: photoLibraryRepository
        )

        return PhotoLibraryViewModel(tabbarViewModel: tabbarViewModel,
                                     useCase: useCase,
                                     imageUseCase: imageUseCase)
    }

    func makeImageViewerViewModel(photoDetails: [PhotoDetail], index: Int, canDelete: Bool = false) -> ImageViewerViewModel {

        let imageUseCase = DefaultImageViewerUseCase(
            repository: photoLibraryRepository,
            labelRepository: labelDataRepository,
            dataRepository: photoDataRepository
        )

        return ImageViewerViewModel(photoDetails: photoDetails,
                                    initialIndex: index,
                                    imageUseCase: imageUseCase,
                                    canDelete: canDelete)
    }
}
