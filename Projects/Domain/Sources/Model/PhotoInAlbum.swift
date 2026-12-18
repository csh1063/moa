//
//  PhotoInAlbum.swift
//  Domain
//
//  Created by sanghyeon on 3/11/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public enum LoadPhotoOptionType {
    case maxSize
    case specialSize(CGSize)
}

public enum PhotoPermission {
    case fullAccess    // authorized
    case limitedAccess // limited
    case denied        // denied, restricted
    case notDetermined

    public var access: Bool {
        return self == .fullAccess || self == .limitedAccess
    }
}

public struct PhotoList {
    public let title: String
    public let photos: [PhotoInAlbum]
    public let hasNext: Bool
    public let totalCount: Int

    public init(title: String, photos: [PhotoInAlbum], hasNext: Bool, totalCount: Int) {
        self.title = title
        self.photos = photos
        self.hasNext = hasNext
        self.totalCount = totalCount
    }
}

public struct PhotoInAlbum: Hashable {

    public let localIdentifier: String
    public let createdDate: Date?
    public let latitude: Double?
    public let longitude: Double?
    public var photo: Photo?
    public var isUnanalysis: Bool = false
    public let mediaKind: PhotoMediaKind
    public var isVideo: Bool { mediaKind == .video }

    public init(id: String, createdDate: Date? = nil, latitude: Double? = nil, longitude: Double? = nil, mediaKind: PhotoMediaKind = .photo) {
        self.localIdentifier = id
        self.createdDate = createdDate
        self.latitude = latitude
        self.longitude = longitude
        self.mediaKind = mediaKind
    }

    public static func == (lhs: PhotoInAlbum, rhs: PhotoInAlbum) -> Bool {
        lhs.localIdentifier == rhs.localIdentifier
    }
}
