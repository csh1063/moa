//
//  TravelAlbumCellViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 5/30/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import Domain

struct TravelAlbumCellViewModel: AlbumCellViewModel {

    var id: UUID
    var localIdentifier: String
    var displayName: String
    var formattedDate: String
    var photoCount: Int

    var album: Album

    let dateRangeText: String

    init(album: Album) {
        self.id = album.id
        self.localIdentifier = album.coverPhotoIdentifier ?? ""
        self.displayName = album.displayName.replacingOccurrences(of: "_", with: " ")
        self.formattedDate = ""
        self.photoCount = album.photoCount
        self.album = album

        let formatter = DateIntervalFormatter()
        formatter.locale = Locale(identifier: "ko")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none

        if let startDate = album.startDate, let endDate = album.endDate {
            self.dateRangeText = formatter.string(from: startDate, to: endDate)
        } else {
            self.dateRangeText = "-"
        }
    }
}
