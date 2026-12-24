//
//  UserDefaultsKey.swift
//  Data
//
//  Created by sanghyeon on 5/1/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

public enum UserDefaultsKey {
    public static let lastAnalyzedDate = "lastAnalyzedDate"
    public static let lastLocationAnalyzedDate = "lastLocationAnalyzedDate"
    public static let displayMode = "displayMode"
    public static let autoNewAnalysis = "autoNewAnalysis"
    public static let showOnboarding = "showOnboarding"
    public static let showConsent = "showConsent"
    /// 이 기기에서 지난 분석이 사진 한 장당 걸린 시간(초) — 분석 시작 안내의 예상 시간 계산용
    public static let analysisSecondsPerPhoto = "analysisSecondsPerPhoto"
    /// 예전 버전이 분석 못 한 사진에도 찍은 analyzedAt을 한 번 지웠는지 — 지운 뒤로는 analyzedAt만 보고 분석 여부를 판단한다
    public static let legacyAnalyzedAtCleared = "legacyAnalyzedAtCleared"
}
