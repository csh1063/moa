//
//  LocationAlbumCellViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 5/30/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import Domain

struct LocationAlbumCellViewModel: AlbumCellViewModel {

    var id: UUID
    var localIdentifier: String
    var displayName: String
    var formattedDate: String
    var photoCount: Int

    var album: Album

    let subText: String           // 구/군 ex) "마포구 · 성동구"
    let isMost: Bool
    let pinColor: UIColor

    init(album: Album, isMost: Bool) {
        self.id = album.id
        self.localIdentifier = album.coverPhotoIdentifier ?? ""
        self.displayName = album.displayName.replacingOccurrences(of: "_", with: " ")
        self.formattedDate = ""
        self.photoCount = album.photoCount
        self.album = album

        self.isMost               = isMost
        self.pinColor             = isMost ? Theme.primary : Theme.secondary

        self.subText = album.keywords.joined(separator: ", ")
    }

    // isMost/pinColor 교체용 (AlbumViewModel 내부에서 사용)
    init(copying vm: LocationAlbumCellViewModel, isMost: Bool) {
        self.id = vm.id
        self.localIdentifier      = vm.localIdentifier
        self.displayName          = vm.displayName
        self.formattedDate = vm.formattedDate
        self.photoCount           = vm.photoCount
        self.album = vm.album

        self.subText              = vm.subText
        self.isMost               = isMost
        self.pinColor             = isMost ? Theme.primary : Theme.secondary
    }
}
