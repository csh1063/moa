//
//  PhotoCellItemViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 3/16/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Domain
import UIKit

struct PhotoCellItemViewModel: Hashable {
    let localIdentifier: String
    let formattedDate: String               // 날짜
    let labels: [String] = []               // CoreML 분석 라벨
    var isSelected: Bool = false            // 선택 상태
    var isFavorite: Bool = false            // 즐겨찾기
    var isUnanalysis: Bool
    let mediaKind: PhotoMediaKind
    var isVideo: Bool { mediaKind == .video }

//    let photo: PhotoInAlbum

    init(localIdentifier: String, isUnanalysis: Bool = false, mediaKind: PhotoMediaKind = .photo) {
        self.localIdentifier = localIdentifier
        self.formattedDate = ""
        self.isUnanalysis = isUnanalysis
        self.mediaKind = mediaKind
    }
//    init(photo: PhotoInAlbum, imageLoader: any ImageLoadable) {
//        self.localIdentifier = photo.localIdentifier
//        self.formattedDate = ""
//        self.photo = photo
//        self.imageLoader = imageLoader
//    }

    static func == (lhs: PhotoCellItemViewModel, rhs: PhotoCellItemViewModel) -> Bool {
        lhs.localIdentifier == rhs.localIdentifier
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(localIdentifier)
    }
}
