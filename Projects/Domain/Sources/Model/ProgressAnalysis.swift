//
//  ProgressAnalysis.swift
//  Domain
//
//  Created by sanghyeon on 3/17/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

public struct ProgressAnalysis {
    public let photo: Photo
//    public let labels: [PhotoLabel]
    public let state: ProgressState
    /// 저장할 때 "라벨 분석 끝"(analyzedAt)으로 표시할지 — 이미지를 못 불러왔거나 주소만 저장할 땐 false여야 다음 분석에서 다시 대상이 된다
    public let marksAnalyzed: Bool

    public init(
        photo: Photo,
//        labels: [PhotoLabel],
        state: ProgressState,
        marksAnalyzed: Bool = true) {
        self.photo = photo
//        self.labels = labels
        self.state = state
        self.marksAnalyzed = marksAnalyzed
    }
}
