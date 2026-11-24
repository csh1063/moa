//
//  AnalysisEvent.swift
//  Domain
//
//  Copyright © 2026 sanghyeon. All rights reserved.
//

/// 분석 스트림이 보내는 이벤트 — 사진별 진행률과 단계 완료 신호가 보낸 순서대로 한 줄로 온다
public enum AnalysisEvent {
    case progress(ProgressAnalysis)
    /// 사진 기본 정보 저장 끝 — 날짜/영상 앨범을 만들 수 있다
    case basicScanCompleted
    /// 주소 변환 끝 — 여행/지역 앨범을 만들 수 있다
    case addressCompleted
    /// 라벨+얼굴 분석 끝 — 얼굴/동물/카테고리 앨범을 만들 수 있다
    case labelCompleted
}
