//
//  RepositoryFactory.swift
//  Data
//
//  Created by sanghyeon on 3/26/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Domain
import SwiftData

public final class RepositoryFactory {

    private let container: ModelContainer
    private let serviceFactory: ServiceFactory

    public init(container: ModelContainer, serviceFactory: ServiceFactory) {
        #if DEBUG
        Self.logInferredInverses(container)
        #endif
        self.container = container
        self.serviceFactory = serviceFactory
    }

    public lazy var photoLibraryRepository: PhotoLibraryRepository = {
        DefaultPhotoLibraryRepository(
            libraryService: serviceFactory.photoLibraryService,
            permissionService: serviceFactory.permissionService
        )
    }()

    public lazy var photoAnalysisRepository: PhotoAnalysisRepository = {
        DefaultPhotoAnalysisRepository(
            analysisService: serviceFactory.photoAnalysisService,
            libraryService: serviceFactory.photoLibraryService,
            geocoderService: serviceFactory.geocoderService,
            networkService: serviceFactory.networkService,
            faceEmbeddingService: serviceFactory.faceEmbeddingService,
            animalEmbeddingService: serviceFactory.animalEmbeddingService
        )
    }()

    public lazy var photoDataRepository: PhotoDataRepository = {
        DefaultPhotoDataRepository(container: container)
    }()

    public lazy var albumDataRepository: AlbumDataRepository = {
        DefaultAlbumDataRepository(container: container)
    }()

    public lazy var photoLabelDataRepository: PhotoLabelDataRepository = {
        DefaultPhotoLabelDataRepository(container: container)
    }()

    public lazy var photoCategoryRepository: PhotoCategoryRepository = {
        DefaultPhotoCategoryRepository(service: serviceFactory.photoCategoryService)
    }()

    public lazy var geoRepository: GeoRepository = {
        DefaultGeoRepository(service: serviceFactory.networkService)
    }()

    public lazy var userDefaultRepository: UserDefaultRepository = {
        DefaultUserDefaultRepository(service: serviceFactory.userDefaultsService)
    }()

    public lazy var permissionRepository: PermissionRepository = {
        DefaultPermissionRepository(service: serviceFactory.permissionService)
    }()

    public lazy var settingsRepository: SettingsRepository = {
        DefaultSettingsRepository(service: serviceFactory.networkService)
    }()

    public lazy var faceClusterRepository: FaceClusterRepository = {
        DefaultFaceClusterRepository(
            container: container,
            clusterService: serviceFactory.faceClusterService)
    }()

    public lazy var animalClusterRepository: AnimalClusterRepository = {
        DefaultAnimalClusterRepository(
            container: container,
            clusterService: serviceFactory.animalClusterService)
    }()

    public lazy var travelRepository: TravelDetectionRepository = {
        DefaultTravelDetectionRepository(
            geocoderService: serviceFactory.geocoderService
        )
    }()

    public lazy var homeZoneRepository: HomeZoneRepository = {
        DefaultHomeZoneRepository(container: container)
    }()

    public lazy var similarRepository: SimilarPhotoClusterRepository = {
        DefaultSimilarPhotoClusterRepository(container: container)
    }()

    public lazy var remoteConfigRepository: RemoteConfigRepository = {
        DefaultRemoteConfigRepository(service: serviceFactory.remoteConfigService)
    }()

    public lazy var legacyAccessRepository: LegacyAccessRepository = {
        DefaultLegacyAccessRepository(service: serviceFactory.keychainService)
    }()

    #if DEBUG
    /// inverse를 코드에 안 적은 관계를 SwiftData가 실행 중에 짝으로 추론했는지 확인용 — 짝이면 entity.cluster 설정마다 반대쪽 배열도 갱신된다
    static func logInferredInverses(_ container: ModelContainer) {
        let pairs: [(entity: String, relationship: String)] = [
            ("FaceEmbeddingEntity", "cluster"), ("ClusterEntity", "faceEmbeddings"),
            ("AnimalEmbeddingEntity", "cluster"), ("AnimalClusterEntity", "animalEmbeddings"),
            ("PhotoEntity", "albums")  // 비교용: 코드에 inverse를 적은 관계
        ]
        for pair in pairs {
            let relationship = container.schema.entitiesByName[pair.entity]?.relationshipsByName[pair.relationship]
            debugLog("🔗 [inverse] \(pair.entity).\(pair.relationship) → \(relationship?.inverseName ?? "없음")")
        }
    }
    #endif
}
