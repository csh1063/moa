//
//  FaceAlbumCellViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 5/30/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import Domain

struct FaceAlbumCellViewModel: AlbumCellViewModel {

    var id: UUID
    var localIdentifier: String
    var displayName: String
    var formattedDate: String
    var photoCount: Int

    var album: Album
    /// 커버 사진 안의 얼굴 위치 — 화면 뷰모델이 셀 목록을 만들 때 일괄 조회해서 넣어준다
    let coverBoundingBox: CGRect?

    let isNamed: Bool             // 사용자가 이름 지정했는지
    let isHighlighted: Bool       // "나"로 지정된 경우

    init(album: Album, coverBoundingBox: CGRect?) {
        self.id = album.id
        self.localIdentifier = album.coverPhotoIdentifier ?? ""
        self.displayName = album.displayName.replacingOccurrences(of: "_", with: " ")
        self.formattedDate = ""
        self.photoCount = album.photoCount
        self.album = album
        self.coverBoundingBox = coverBoundingBox

        self.isNamed       = album.isRenamed
        // 저장된 값은 로케일과 무관하게 원문 "나"라서 로컬라이즈하지 않고 비교한다
        self.isHighlighted = album.displayName == "나"
    }

    var faceCellViewModel: FaceCellViewModel {
        FaceCellViewModel(photoId: localIdentifier, boundingBox: coverBoundingBox)
    }
}
