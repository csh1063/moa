//
//  AnimalAlbumCellViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 7/19/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import Domain

/// FaceAlbumCellViewModel과 동일한 패턴 — "나" 자동 하이라이트 개념만 없다 (동물에는 해당 없음)
struct AnimalAlbumCellViewModel: AlbumCellViewModel {

    var id: UUID
    var localIdentifier: String
    var displayName: String
    var formattedDate: String
    var photoCount: Int

    var album: Album
    /// 커버 사진 안의 동물 위치 — 화면 뷰모델이 셀 목록을 만들 때 일괄 조회해서 넣어준다
    let coverBoundingBox: CGRect?

    let isNamed: Bool

    init(album: Album, coverBoundingBox: CGRect?) {
        self.id = album.id
        self.localIdentifier = album.coverPhotoIdentifier ?? ""
        self.displayName = album.displayName.replacingOccurrences(of: "_", with: " ")
        self.formattedDate = ""
        self.photoCount = album.photoCount
        self.album = album
        self.coverBoundingBox = coverBoundingBox

        self.isNamed = album.isRenamed
    }

    var animalCellViewModel: AnimalCellViewModel {
        AnimalCellViewModel(photoId: localIdentifier, boundingBox: coverBoundingBox)
    }
}
