//
//  AnimalCellViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 7/19/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit

/// 동물 앨범 커버를 전체 사진이 아니라 동물만 크롭해서 보여주기 위한 데이터 — FaceCellViewModel과 동일한 패턴
struct AnimalCellViewModel {
    let photoId: String
    /// Vision 정규화 좌표(원점 좌하단, 0~1) — 없으면 원본 그대로 보여준다
    let boundingBox: CGRect?
    /// 박스보다 얼마나 넓게 자를지
    let cropScale: CGFloat = 1
}
