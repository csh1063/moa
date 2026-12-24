//
//  AlbumDIContainer.swift
//  Presentation
//
//  Created by sanghyeon on 1/5/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Domain

@MainActor
public final class AlbumDIContainer {

    let appDIContainer: AppDIContainer

    public init(appDIContainer: AppDIContainer) {
        self.appDIContainer = appDIContainer
    }

    func makeAlbumViewModel(tabbarViewModel: TabbarViewModel) -> AlbumViewModel {

        let imageUseCase = DefaultPhotoImageUseCase(
            repository: appDIContainer.photoLibraryRepository
        )

        let albumUseCase = DefaultAlbumUseCase(
            albumRepository: appDIContainer.albumDataRepository,
            faceClusterRepository: appDIContainer.faceClusterRepository,
            animalClusterRepository: appDIContainer.animalClusterRepository
        )

        return AlbumViewModel(tabbarViewModel: tabbarViewModel,
                              imageUseCase: imageUseCase,
                              albumUseCase: albumUseCase)
    }

    func makeDetailDIContainer(album: Album, isSelectMode: Bool) -> AlbumDetailDIContainer {
        AlbumDetailDIContainer(
            source: .album(album),
            photoLibraryRepository: appDIContainer.photoLibraryRepository,
            albumDataRepository: appDIContainer.albumDataRepository,
            labelRepository: appDIContainer.photoLabelDataRepository,
            faceClusterRepository: appDIContainer.faceClusterRepository,
            animalClusterRepository: appDIContainer.animalClusterRepository,
            photoDataRepository: appDIContainer.photoDataRepository,
            travelRepository: appDIContainer.travelRepository,
            isSelectMode: isSelectMode
        )
    }

    func makePhotoLibraryDIContainer() -> PhotoLibraryDIContainer {
        PhotoLibraryDIContainer(
            photoLibraryRepository: appDIContainer.photoLibraryRepository,
            photoDataRepository: appDIContainer.photoDataRepository,
            labelDataRepository: appDIContainer.photoLabelDataRepository,
            albumDataRepository: appDIContainer.albumDataRepository
        )
    }

    func makeListDIContainer(from: String) -> AlbumListDIContainer {
        AlbumListDIContainer(
            from: from,
            photoLibraryRepository: appDIContainer.photoLibraryRepository,
            albumDataRepository: appDIContainer.albumDataRepository,
            photoLabelDataRepository: appDIContainer.photoLabelDataRepository,
            faceClusterRepository: appDIContainer.faceClusterRepository,
            animalClusterRepository: appDIContainer.animalClusterRepository,
            photoDataRepository: appDIContainer.photoDataRepository,
            travelRepository: appDIContainer.travelRepository
        )
    }
}
