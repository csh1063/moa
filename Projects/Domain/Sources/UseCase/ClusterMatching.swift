//
//  ClusterMatching.swift
//  Domain
//
//  Created by sanghyeon on 12/14/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//
//  다시 묶은 그룹이 기존 어느 앨범(묶음)인지 정하는 규칙 — 얼굴·동물 클러스터 저장소가 같이 쓴다.
//  중심값 비교만 쓰면 중심값이 조금 흔들려도 같은 대상이 새 앨범으로 갈라졌다(12/14 반려동물 앨범 2개씩).

import Foundation

public enum ClusterMatching {
    /// 멤버마다 원래 속했던 묶음(없으면 nil)을 받아, 원래 묶음이 있던 멤버의 과반이 한 묶음에 있었으면 그 묶음을 돌려준다.
    /// 새 멤버(nil)는 세지 않는다 — 새 사진이 많이 들어와도 기존 앨범을 알아본다. 반반이면 nil(중심값 비교로 넘긴다).
    public static func previousOwner<Owner: Hashable>(of owners: [Owner?]) -> Owner? {
        let counts = owners.compactMap { $0 }.reduce(into: [Owner: Int]()) { $0[$1, default: 0] += 1 }
        let total = counts.values.reduce(0, +)
        guard let best = counts.max(by: { $0.value < $1.value }), best.value * 2 > total else { return nil }
        return best.key
    }
}
