//
//  MyPageViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 12/22/25.
//  Copyright © 2025 sanghyeon. All rights reserved.
//

import Foundation
import Combine
import Domain
import UIKit

enum MyPageViewModelAction {
    case move(MyCellData)
    /// 테스트용 — 미분석 사진이 왜 분석이 안 됐는지 직접 본다
    case showUnanalyzedPhotos([Photo])
}

final class MyPageViewModel: BaseViewModel {

    enum Input {
        case appear
        case analysis
        case clear
        case selectItem(MyCellData)
    }

    struct Output {
        let cellTyps: AnyPublisher<[MyCellHeader: [MyCellData]], Never>
    }

    @Published private var cellTypes: [MyCellHeader: [MyCellData]] = [:]
    private var libraryCount: Int = 0
    private var photoCount: Int = 0
    private var analyzedDate: String = "-"
    private var analyzedDataSize: String = ""
    private var unanalysisCount: Int = 0
    private var photoPermission: String = ""
    private var displayMode: String = ""
    private var version: String = ""
    private var frequentPlaceCount: Int = 0

    let input = PassthroughSubject<Input, Never>()

    var onAction: ((MyPageViewModelAction) -> Void)?

    private var tabbarViewModel: TabbarViewModel
    private var myPageUseCase: MyPageUseCase
    private let frequentPlaceUseCase: FrequentPlaceUseCase
    private var cancellables = Set<AnyCancellable>()

    init(tabbarViewModel: TabbarViewModel, myPageUseCase: MyPageUseCase, frequentPlaceUseCase: FrequentPlaceUseCase) {
        self.tabbarViewModel = tabbarViewModel
        self.myPageUseCase = myPageUseCase
        self.frequentPlaceUseCase = frequentPlaceUseCase

        super.init()

        self.cells()
        self.bind()
    }

    func transform() -> Output {
        return Output(
            cellTyps: $cellTypes.eraseToAnyPublisher()
        )
    }

    func send(_ input: Input) {
        self.input.send(input)
    }

    private func bind() {
        self.input.sink { [weak self] input in
            guard let self else { return }
            Task { @MainActor in await self.handle(input) }
        }
        .store(in: &cancellables)

        self.tabbarViewModel.transform()
            .isComplete
            .sink { isComplete in
                if isComplete {
                    self.send(.appear)
                }
            }
            .store(in: &cancellables)
    }

    private func handle(_ input: Input) async {
        switch input {
        case .appear:
            await loadAll()
        case .analysis:
            tabbarViewModel.send(.analysis)
        case .clear:
            tabbarViewModel.send(.clear)
        case let .selectItem(data):
            switch data.type {
            case .unanalysisPhoto:
                #if DEBUG
                guard let photos = try? await myPageUseCase.unanalyzedPhotos(), !photos.isEmpty else { return }
                onAction?(.showUnanalyzedPhotos(photos))
                #endif
            case .allLibraryPhoto, .allPhoto, .analyzedDate: break
            case .analysis: tabbarViewModel.send(.analysis)
            case .libraryImport: tabbarViewModel.send(.importLibraryAlbum)
            case .reAutoAlbum: tabbarViewModel.send(.reAutoAlbum)
            case .reset: tabbarViewModel.send(.clear)
            case .locationAnalysis, .locationAutoAlbum: break
            case .autoAnalysis: break // toggle
            case .photoPermission:
                showAlert(
                    title: String(localized: "사진 접근 권한", bundle: .module),
                    message: String(localized: "설정에서 사진 접근 권한을 변경할 수 있어요.", bundle: .module),
                    buttons: [
                        AlertButtonConfig(title: String(localized: "취소", bundle: .module), style: .cancel, action: nil),
                        AlertButtonConfig(title: String(localized: "설정으로 이동", bundle: .module), style: .default) {
                            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                            UIApplication.shared.open(url)
                        }
                    ]
                )
            case .version:
                if let url = URL(string: AppStoreInfo.urlString) {
                    await UIApplication.shared.open(url)
                }
            case .displayMode:
                await self.nextDisplayMode()
            default:
                self.onAction?(.move(data))
            }
        }
    }

    func changeDisplayMode(_ mode: String) async {
        do {
            let value = DisplayMode.from(mode).rawValue
            try await myPageUseCase.changeDisplayMode(value)

            if let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow }) {

                UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve) {
                    window.overrideUserInterfaceStyle = DisplayMode(value).style
                }
            }

            self.displayMode = DisplayMode(value).text
            self.cells()
        } catch {
            debugLog("error: \(error.localizedDescription)")
        }
    }

    private func nextDisplayMode() async {
        let nextMode = DisplayMode.from(self.displayMode).next.text
        await self.changeDisplayMode(nextMode)
    }

    private func loadAll() async {
        do {
            self.isLoading = true
            async let count = myPageUseCase.photoCount()
            async let date = myPageUseCase.lastAnalyzeDate()
            async let unanalysis = myPageUseCase.photoUnanalysisCount()
            async let permission = myPageUseCase.checkPermission()
            async let displayMode = myPageUseCase.getDisplayMode()
            async let dataSize = myPageUseCase.analysisDataSize()
            self.photoCount = try await count
            self.analyzedDate = relativeDate(from: try await date)
            self.unanalysisCount = try await unanalysis
            
            let rawDataSize = try await dataSize
            self.analyzedDataSize = rawDataSize < 500_000
                ? "0MB"
                : ByteCountFormatter.string(fromByteCount: rawDataSize, countStyle: .file)

            switch try await permission {
            case .fullAccess:
                self.photoPermission = String(localized: "전체 허용", bundle: .module)
            case .limitedAccess:
                self.photoPermission = String(localized: "일부 허용", bundle: .module)
            default:
                self.photoPermission = String(localized: "거부", bundle: .module)
            }

            self.displayMode = DisplayMode(try await displayMode).text
            self.version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
            self.frequentPlaceCount = (try? frequentPlaceUseCase.placeCount()) ?? 0

            self.isLoading = false

            self.cells()
        } catch {

        }
    }

    private func cells() {

        var analyzedItems = if analyzedDate == "-" {
            [
                MyCellData(type: .analyzedDate, value: analyzedDate),
                MyCellData(type: .analyzedData, value: analyzedDataSize),
                MyCellData(type: .analysis)
            ]
        } else {
            [
                MyCellData(type: .analyzedDate, value: analyzedDate),
                MyCellData(type: .analyzedData, value: analyzedDataSize),
                MyCellData(type: .analysis),
                MyCellData(type: .reAutoAlbum)
            ]
        }

        // 분석이 중간에 끊겨 analyzedDate가 아직 "-"여도, 조금이라도 분석된 사진이 있으면 reset은 보여준다
        if photoCount > unanalysisCount {
            analyzedItems.append(MyCellData(type: .reset))
        }

        self.cellTypes = [
            MyCellHeader(name: String(localized: "내 라이브러리", bundle: .module), order: 0): [
                MyCellData(type: .allPhoto, value: String(localized: "\(photoCount.formatted())장", bundle: .module)),
                MyCellData(type: .unanalysisPhoto, value: String(localized: "\(unanalysisCount.formatted())장", bundle: .module)),
                MyCellData(type: .libraryImport)
            ],
            MyCellHeader(name: String(localized: "사진 분석", bundle: .module), order: 10): analyzedItems,
            MyCellHeader(name: String(localized: "정리 옵션", bundle: .module), order: 30): [
                MyCellData(
                    type: .frequentPlaces,
                    value: frequentPlaceCount > 0
                        ? String(localized: "\(frequentPlaceCount)곳", bundle: .module)
                        : String(localized: "없음", bundle: .module)
                )
            ],
//            MyCellHeader(name: "백 그라운드 작업", order: 20): [
//                MyCellData(type: .locationAnalysis, value: "-", isOn: false),
//                MyCellData(type: .locationAutoAlbum, value: "-", isOn: false)
//            ],
//            MyCellHeader(name: "정리 옵션", order: 30): [
//                MyCellData(type: .autoAnalysis, isOn: false, isPrimary: false),
//                MyCellData(type: .continueLocation, isOn: false, isPrimary: false),
//            ],
            MyCellHeader(name: String(localized: "접근 및 권한", bundle: .module), order: 40): [
                MyCellData(type: .terms),
                MyCellData(type: .privacy),
                MyCellData(type: .openSource),
                MyCellData(type: .photoPermission, value: self.photoPermission)
            ],
            MyCellHeader(name: String(localized: "앱 설정", bundle: .module), order: 50): [
                MyCellData(type: .displayMode, value: displayMode),
                MyCellData(type: .feedback),
                MyCellData(type: .versionString, value: version)
            ]
        ]
        
        #if DEBUG
        self.cellTypes[MyCellHeader(name: "실험실", order: 60)] = [
            MyCellData(type: .labels),
            MyCellData(type: .test),
            MyCellData(type: .addressCount),
            MyCellData(type: .homeZone)
        ]
        #endif
    }

    private func relativeDate(from dateString: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        guard let date = formatter.date(from: dateString) else { return "-" }

        let calendar = Calendar.current
        let now = Date()
        let days = calendar.dateComponents([.day], from: date, to: now).day ?? 0
        let weeks = days / 7

        switch days {
        case 0: return String(localized: "오늘", bundle: .module)
        case 1: return String(localized: "어제", bundle: .module)
        case 2...6: return String(localized: "\(days)일 전", bundle: .module)
        case 7...27:
            return weeks == 1 ? String(localized: "1주 전", bundle: .module) : String(localized: "\(weeks)주 전", bundle: .module)
        default:
            let output = DateFormatter()
            output.dateFormat = "yyyy.MM.dd"
            return output.string(from: date)
        }
    }
}
