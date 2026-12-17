//
//  PhotoModelMapper.swift
//  Data
//
//  Created by sanghyeon on 3/13/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Photos
import Domain

extension AlbumAssetEntity {
    func toDomain() -> AlbumAsset {
        return AlbumAsset(
            name: self.name,
            count: self.count,
            collection: self.collection)
    }
}

extension PhotoAssetEntity {
    func toDomain() -> PhotoInAlbum {
        return PhotoInAlbum(
            id: self.asset.localIdentifier,
            createdDate: self.asset.creationDate,
            latitude: self.asset.location?.coordinate.latitude,
            longitude: self.asset.location?.coordinate.longitude,
            mediaKind: self.asset.mediaKind
        )
    }
}

extension PHAsset {
    var mediaKind: PhotoMediaKind {
        if mediaType == .video { return .video }
        if mediaSubtypes.contains(.photoLive) { return .live }
        if representsBurst { return .burst }
        return .photo
    }
}

extension PhotoAssetListEntity {
    func toDomain() -> PhotoList {
        return PhotoList(
            title: self.title,
            photos: self.photos.map {$0.toDomain()},
            hasNext: self.hasNext,
            totalCount: self.totalCount)
    }
}
