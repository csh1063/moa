//
//  UserDefaultRepository.swift
//  Domain
//
//  Created by sanghyeon on 5/1/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public protocol UserDefaultRepository {
    func saveAnalyzedDate() async throws
    func fetchAnalyzedDate() async throws -> String
    func resetAnalyzedDate() async throws
    func saveLocationAnalyzedDate() async throws
    func fetchLocationAnalyzedDate() async throws -> String
    func saveDisplayMode(_ mode: String) async throws
    func fetchDisplayMode() async throws -> String
    func saveAutoNewAnalysis(isOn: Bool) async throws
    func fetchAutoNewAnalysis() async throws -> Bool?
    func saveOnboarding(isShown: Bool) async throws
    func showOnboarding() async throws -> Bool
    func saveConsent(isShown: Bool) async throws
    func showConsent() async throws -> Bool

    /// 이 기기에서 분석이 사진 한 장당 걸린 시간(초) — 아직 잰 적 없으면 nil
    func fetchAnalysisSecondsPerPhoto() async throws -> Double?
    func saveAnalysisSecondsPerPhoto(_ seconds: Double) async throws
}
