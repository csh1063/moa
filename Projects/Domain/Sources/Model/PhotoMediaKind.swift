//
//  PhotoMediaKind.swift
//  Domain
//
//  Created by sanghyeon on 12/14/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

/// 그리드 표시·뷰어 재생 방식을 정하는 사진 종류 — DB에 저장하지 않고 표시할 때 사진 앱에서 읽는다
/// (사진 앱에서 라이브를 끄거나 연사 대표를 바꾸면 값이 바뀌기 때문). 라이브·연사·영상은 서로 겹치지 않는다
public enum PhotoMediaKind: Hashable, Sendable {
    case photo
    case video
    case live
    case burst
}
