//
//  PhotoDetail.swift
//  Domain
//
//  Created by sanghyeon on 5/8/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public struct PhotoDetail {
    public let id: String
    public let createdDate: Date?
    public var photo: Photo?
    public var labels: [PhotoLabel] = []
    /// 사진 앱 기준 종류 — nil이면 아직 모름(DB 사진은 영상 여부만 알아서 뷰어가 사진 앱에 묻는다)
    public var mediaKind: PhotoMediaKind?
    public var isVideo: Bool { mediaKind == .video }

    public init(id: String, createdDate: Date?, photo: Photo? = nil, mediaKind: PhotoMediaKind? = nil) {
        self.id = id
        self.createdDate = createdDate
        self.photo = photo
        self.mediaKind = mediaKind ?? (photo?.isVideo == true ? .video : nil)
    }
}
