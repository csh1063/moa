//
//  MyPageDIContainer.swift
//  Presentation
//
//  Created by sanghyeon on 1/5/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Domain

@MainActor
public final class MyPageDIContainer {

    let appDIContainer: AppDIContainer

    public init(appDIContainer: AppDIContainer) {
        self.appDIContainer = appDIContainer
    }

    func makeMyPageViewModel(tabbarViewModel: TabbarViewModel) -> MyPageViewModel {

        let useCase = DefaultMyPageUseCase(
            photoLibraryRepository: appDIContainer.photoLibraryRepository,
            photoDataRepository: appDIContainer.photoDataRepository,
            userDefaultRepository: appDIContainer.userDefaultRepository,
            albumDataRepository: appDIContainer.albumDataRepository
        )

        return MyPageViewModel(
            tabbarViewModel: tabbarViewModel,
            myPageUseCase: useCase,
            frequentPlaceUseCase: makeFrequentPlaceUseCase()
        )
    }

    func makeFrequentPlaceListViewModel() -> FrequentPlaceListViewModel {
        FrequentPlaceListViewModel(useCase: makeFrequentPlaceUseCase())
    }

    private func makeFrequentPlaceUseCase() -> FrequentPlaceUseCase {
        DefaultFrequentPlaceUseCase(
            homeZoneRepository: appDIContainer.homeZoneRepository,
            photoDataRepository: appDIContainer.photoDataRepository
        )
    }

    func makeFeedbackViewModel() -> FeedbackViewModel {
        let useCase = DefaultFeedbackUseCase(
            repository: appDIContainer.settingsRepository
        )

        return FeedbackViewModel(useCase: useCase)
    }

    func makeLabelsDIContainer(isLabel: Bool) -> LabelsDIContainer {
        LabelsDIContainer(
            isLabel: isLabel,
            photoDataRepository: appDIContainer.photoDataRepository,
            photoLabelDataRepository: appDIContainer.photoLabelDataRepository
        )
    }

    func makeHomeZoneLabViewController() -> HomeZoneLabViewController {
        HomeZoneLabViewController(
            homeZoneRepository: appDIContainer.homeZoneRepository,
            photoDataRepository: appDIContainer.photoDataRepository
        )
    }

    /// 미분석 사진 목록 — 앨범 상세 화면을 바탕 앨범 없이 띄운다(보기·공유만)
    func makeUnanalyzedPhotosDIContainer(photos: [Photo]) -> AlbumDetailDIContainer {
        AlbumDetailDIContainer(
            source: .filtered(title: "미분석 사진", photos: photos, sourceAlbumId: nil),
            photoLibraryRepository: appDIContainer.photoLibraryRepository,
            albumDataRepository: appDIContainer.albumDataRepository,
            labelRepository: appDIContainer.photoLabelDataRepository,
            faceClusterRepository: appDIContainer.faceClusterRepository,
            animalClusterRepository: appDIContainer.animalClusterRepository,
            photoDataRepository: appDIContainer.photoDataRepository,
            travelRepository: appDIContainer.travelRepository,
            isSelectMode: false
        )
    }

    func makePhotoTestDIContainer() -> PhotoTestDIContainer {
        PhotoTestDIContainer(
            photoDataRepository: appDIContainer.photoDataRepository,
            geoRepository: appDIContainer.geoRepository
        )
    }
}
