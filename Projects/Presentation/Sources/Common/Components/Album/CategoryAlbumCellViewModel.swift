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
        switch album.name {
        case "사람":
            systemIconName = "lucide_user_round"
            iconColor = Theme.primary
        case "여행":
            systemIconName = "lucide_tickets"
            iconColor = Theme.secondary
        case "자연":
            systemIconName = "lucide_trees"
            iconColor = Theme.positive
        case "음식":
            systemIconName = "lucide_bowl_chopsticks"
            iconColor = Theme.warning
        case "동물":
            systemIconName = "lucide_paw_print"
            iconColor = UIColor("#A0784E")
        case "특별한 날":
            systemIconName = "lucide_party_popper"
            iconColor = UIColor("#EE7BB0")
        case "공간":
            systemIconName = "lucide_armchair"
            iconColor = UIColor("#9B8AFB")
        case "문서와 쿠폰":
            systemIconName = "lucide_square_dashed_text"
            iconColor = UIColor("#8E9AAF")
        case "video":   // 영상 앨범(from "video")은 영어 이름으로 만든다
            systemIconName = "lucide_video"
            iconColor = UIColor("#3A3A3C")
        default:
            systemIconName = "lucide_image"
            iconColor = Theme.textTertiary
        }
    }
}
