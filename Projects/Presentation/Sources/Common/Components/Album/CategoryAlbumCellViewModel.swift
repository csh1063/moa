//
//  CategoryAlbumCellViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 5/30/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import Domain

struct CategoryAlbumCellViewModel: AlbumCellViewModel {

    var id: UUID
    var localIdentifier: String
    var displayName: String
    var formattedDate: String
    var photoCount: Int

    var album: Album

    let systemIconName: String
    let iconColor: UIColor

    init(album: Album) {
        self.id = album.id
        self.localIdentifier = album.coverPhotoIdentifier ?? ""
        self.displayName = album.displayName.replacingOccurrences(of: "_", with: " ")
        self.formattedDate = ""
        self.photoCount = album.photoCount
        self.album = album

        // album.name == PhotoCategoriesRule.json의 한글 키(로케일 무관)
        (systemIconName, iconColor) = Self.icon(forCategoryName: album.name)
    }

    /// 카테고리(컬렉션) 앨범 아이콘·색 — 메인 컬렉션 셀과 여행 분류순 줄 제목이 같이 쓴다
    static func icon(forCategoryName name: String) -> (iconName: String, color: UIColor) {
        switch name {
        case "사람":
            return ("lucide_user_round", Theme.primary)
        case "여행":
            return ("lucide_tickets", Theme.secondary)
        case "자연":
            return ("lucide_trees", Theme.positive)
        case "음식":
            return ("lucide_bowl_chopsticks", Theme.warning)
        case "동물":
            return ("lucide_paw_print", UIColor("#A0784E"))
        case "특별한 날":
            return ("lucide_party_popper", UIColor("#EE7BB0"))
        case "공간":
            return ("lucide_armchair", UIColor("#9B8AFB"))
        case "문서와 쿠폰":
            return ("lucide_square_dashed_text", UIColor("#8E9AAF"))
        // 영상·라이브·연사 앨범은 영어 종류 키로 만든다(AutoAlbumUseCase.createMediaAlbumsCore)
        case "video":
            return ("lucide_video", UIColor("#3A3A3C"))
        case "live":
            return ("lucide_target", UIColor("#5B8DEF"))
        case "burst":
            return ("lucide_layers_horizontal", UIColor("#2FA9A0"))
        default:
            return ("lucide_image", Theme.textTertiary)
        }
    }
}
