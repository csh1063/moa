//
//  AlbumDetailViewModel.swift
//  Presentation
//
//  Created by sanghyeon on 3/26/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import Combine
import Domain
#if DEBUG
import Vision
#endif

enum AlbumDetailViewModelAction {
    case options(album: Album)
    /// "분류순" 더보기로 들어간 화면(실제 앨범 아님)의 "..." 메뉴 — 공유 한 줄짜리 미니 시트
    case optionsFiltered(photos: [Photo])
    case pop
    case selectPhoto(_ photoDetails: [PhotoDetail], index: Int, inSelectionMode: Bool)
    case pickMergeTarget(candidates: [AlbumMergeCandidate], isTravel: Bool, currentAlbum: Album)
    case pickSplitClusters(clusters: [FaceClusterSummary])
    case pickTravelerManagement(travelers: [Album], others: [Album])
    /// 대표 사진 후보를 골랐을 때 — 실제 적용 전에 미리보기 화면을 띄워달라는 요청
    case previewCover(album: Album, candidateId: String)
    /// 여행 앨범 "분류순"의 한 줄(사람/자연/음식/공간) "더보기" — 교집합 사진만 보는 화면으로 이동
    case showFiltered(title: String, photos: [Photo], sourceAlbumId: UUID)
    /// 공유 시트까지 실제로 띄워달라는 요청 (전체 공유 / 선택한 것만 공유 공통)
    case share(photos: [Photo])
}

@MainActor
protocol AlbumDetailViewModelDelegate: AnyObject {
    func save(name: String)
    func deleteAlert()
    func changeMode(_ mode: AlbumDetailPageMode)
    func mergeTapped()
    func mergeInto(albumIds: [UUID])
    func splitTapped()
    func splitInto(clusterIds: [UUID])
    func travelerManagementTapped()
    func saveTravelerManagement(travelerIds: [UUID])
    func refreshAfterPhotosAdded()
    /// 대표 사진 미리보기 화면에서 "선택"을 확정했을 때만 실제로 저장
    func setCover(id: String)
    /// 더보기 옵션시트의 "전체 공유" — 사진 목록은 ViewModel이 들고 있어서 델리게이트로 받는다
    func shareAllTapped()
}

/// 앨범 상세 데이터 소스 — 실제 앨범이거나, 분류순 "더보기"의 (여행 사진 ∩ 사람/카테고리 사진) 화면
public enum AlbumDetailSource {
    case album(Album)
    /// sourceAlbumId는 이 필터링의 바탕이 된 진짜 여행 앨범 id — 삭제/제외가 거기에 그대로 반영되게 한다
    case filtered(title: String, photos: [Photo], sourceAlbumId: UUID)
}

@MainActor
public final class AlbumDetailViewModel: BaseViewModel {

    enum Input {
        case appear
        case refresh
        /// 그리드 끝에 가까워졌을 때 — 다음 페이지를 읽는다
        case loadMore
        case more
        case dismiss
        case selectItem(id: String, inSelectionMode: Bool)
        case deleteSelected(ids: [String])
        case excludeSelected(ids: [String])
        /// 대표 사진 고르기 모드에서 사진을 탭했을 때 — 바로 적용하지 않고 미리보기부터 요청
        case selectCoverCandidate(id: String)
        /// 대표 사진 고르기 모드에서 영상을 탭했을 때 — 선택 불가 안내
        case tappedVideoAsCoverCandidate
        /// 여행 앨범 날짜순/분류순 토글
        case switchTab(DisplayTab)
        /// 분류순 한 줄의 "더보기"
        case tapMore(sectionId: UUID)
        /// 분류순에서 "선택"을 눌렀을 때 — 팝업 없이 날짜순으로 돌려놓기만 한다(선택 모드 진입 자체는 VC가 바로 이어서 처리)
        case enterSelectModeFromCategoryTab
        /// 더보기 옵션시트의 "전체 공유"
        case shareAll
        /// 선택모드 하단바의 "공유"
        case shareSelected(ids: [String])
    }

    enum DisplayTab: Equatable {
        case date
        case category
    }

    /// 분류순 한 줄(동행자 1명 또는 자연/음식/공간) — id는 그 사람/카테고리 앨범의 실제 id(더보기 매칭용)
    struct AlbumDetailCategorySection: Identifiable {
        let id: UUID
        let title: String
        let photos: [Photo]
    }

    public struct Output {
        let name: AnyPublisher<String, Never>
        let photos: AnyPublisher<[Photo], Never>
        let isLoading: AnyPublisher<Bool, Never>
        let errorMessage: AnyPublisher<String?, Never>
        let selectionMode: AnyPublisher<AlbumDetailPageMode, Never>
        let travelerInfo: AnyPublisher<TravelerInfo?, Never>
        let coverPhotoIdentifier: AnyPublisher<String?, Never>
        let displayTab: AnyPublisher<DisplayTab, Never>
        /// nil이면 아직 계산 중
        let categorySections: AnyPublisher<[AlbumDetailCategorySection]?, Never>
    }

    /// 여행 헤더에 "이름 문구"와 "인원 수"를 분리해서 보여주기 위한 값
    struct TravelerInfo {
        let name: String
        let count: Int
    }

    /// 실제 앨범일 때만 값이 있음 — "분류순" 더보기로 들어온 필터드 화면은 nil (실존 앨범이 아님)
    @Published private var album: Album?
    @Published private var albumName: String
    @Published private var photos: [Photo] = []
    private static let pageSize = 300
    private var hasMorePhotos = false
    private var isLoadingPage = false
    @Published private var errorMessage: String?
    @Published private var selectionMode: AlbumDetailPageMode = .list
    @Published private var travelerInfo: TravelerInfo?
    @Published private var currentCoverId: String?
    @Published private var displayTab: DisplayTab = .date
    @Published private var categorySections: [AlbumDetailCategorySection]?

    /// 필터드 소스일 때 미리 계산되어 들어온 사진 목록 — loadPhotos()가 재조회 대신 이걸 그대로 씀
    private let presetPhotos: [Photo]?
    /// 필터드 소스일 때, 삭제/제외가 실제로 반영될 진짜 여행 앨범 id
    private let filteredSourceAlbumId: UUID?
    private var effectiveAlbumId: UUID? { album?.id ?? filteredSourceAlbumId }

    var onAction: ((AlbumDetailViewModelAction) -> Void)?

    private let input = PassthroughSubject<Input, Never>()
    private(set) var photoDetails: [PhotoDetail] = []

    private let imageUseCase: PhotoImageUseCase
    private let detailUseCase: AlbumDetailUseCase
    private var cancellables = Set<AnyCancellable>()

    /// 얼굴 앨범 디버깅용: 사진 id별 이 앨범에 묶이게 한 얼굴의 boundingBox
    private var faceBoundingBoxes: [String: CGRect] = [:]
    var isFaceAlbum: Bool { album?.from == "face" }
    var isAnimalAlbum: Bool { album?.from == "animal" }
    var isTravelAlbum: Bool { album?.from == "travel" }
    /// 실제 앨범일 때만 "..." 메뉴가 있다 — 분류순 더보기 화면의 메뉴는 공유뿐이라 공유를 숨긴 동안 같이 숨긴다
    var hasOptionsMenu: Bool { album != nil }
    /// AutoAlbumUseCase의 앨범 명명 기준과 동일하게, 당일치기면 "나들이" 아니면 "여행"
    private var tripSuffix: String {
        guard let album, let start = album.startDate, let end = album.endDate,
              Calendar.current.isDate(start, inSameDayAs: end) else {
            return String(localized: "여행", bundle: .module)
        }
        return String(localized: "나들이", bundle: .module)
    }

    public init(source: AlbumDetailSource,
                imageUseCase: PhotoImageUseCase,
                detailUseCase: AlbumDetailUseCase,
                startInSelectionMode: Bool = false) {
        switch source {
        case .album(let album):
            self.album = album
            // 얼굴 앨범은 직접 지은 이름만 보여준다 — 빈 문자열이면 네비바 버튼 비율이 깨져서 공백 한 칸을 쓴다
            self.albumName = Self.computedAlbumName(for: album)
            self.currentCoverId = album.coverPhotoIdentifier
            self.presetPhotos = nil
            self.filteredSourceAlbumId = nil
        case .filtered(let title, let photos, let sourceAlbumId):
            self.album = nil
            self.albumName = title
            self.currentCoverId = nil
            self.presetPhotos = photos
            self.filteredSourceAlbumId = sourceAlbumId
        }
        self.imageUseCase = imageUseCase
        self.detailUseCase = detailUseCase
        self.selectionMode = startInSelectionMode ? .onlySelect : .list
        super.init()
        bind()
    }

    private static func computedAlbumName(for album: Album) -> String {
        ((album.from == "face" || album.from == "animal") && !album.isRenamed) ? " " : album.displayName
    }

    public func transform() -> Output {
        Output(
            name: $albumName.eraseToAnyPublisher(),
            photos: $photos.eraseToAnyPublisher(),
            isLoading: $isLoading.eraseToAnyPublisher(),
            errorMessage: $errorMessage.eraseToAnyPublisher(),
            selectionMode: $selectionMode.eraseToAnyPublisher(),
            travelerInfo: $travelerInfo.eraseToAnyPublisher(),
            coverPhotoIdentifier: $currentCoverId.eraseToAnyPublisher(),
            displayTab: $displayTab.eraseToAnyPublisher(),
            categorySections: $categorySections.eraseToAnyPublisher()
        )
    }

    func send(_ input: Input) {
        self.input.send(input)
    }

    func loadImage(id: String, size: CGSize) async -> UIImage? {
        do {
            guard let cgImage: CGImage = try await imageUseCase.loadImage(id: id, type: .specialSize(size)).cgImage else { return nil }
            return UIImage(cgImage: cgImage)
        } catch {
            return nil
        }
    }

    func loadImageProgressive(id: String, size: CGSize, onImage: @escaping (UIImage?, Bool) -> Void) {
        Task {
            await imageUseCase.loadImageProgressive(id: id, size: size) { (data: ImageData<CGImage>, isFinal) in
                let image = data.cgImage.map { UIImage(cgImage: $0) }
                Task { @MainActor in onImage(image, isFinal) }
            }
        }
    }

    /// 얼굴 앨범 디버깅용: 전체 사진이 아니라 이 앨범에 묶이게 한 얼굴 부분만 크롭해서 반환
    func loadFaceImage(id: String, size: CGSize) async -> UIImage? {
        guard let boundingBox = faceBoundingBoxes[id] else {
            return await loadImage(id: id, size: size)
        }
        do {
            guard let cgImage: CGImage = try await imageUseCase.loadImage(id: id, type: .specialSize(size)).cgImage,
                  let cropped = crop(cgImage, to: boundingBox) else { return nil }
            return UIImage(cgImage: cropped)
        } catch {
            return nil
        }
    }

    #if DEBUG
    /// 임시 확인용 — 동물 상자 영역만 사진 분류(VNClassifyImageRequest)에 넣어 동물별 dog/cat 점수를 찍는다.
    /// 사진마다 상자 하나만 본다(한 사진에 이 앨범 동물이 둘이면 하나만)
    private func logAnimalRegionClassification(boxes: [String: CGRect]) async {
        debugLog("🧪 [영역 분류] 시작 — 동물 \(boxes.count)개")
        for (id, box) in boxes.sorted(by: { $0.key < $1.key }) {
            // 분석 때와 같은 방식(cgImage, 방향 정보 없이)으로 읽어야 상자 좌표가 맞는다
            let loaded: CGImage? = try? await imageUseCase.loadImage(id: id, type: .specialSize(CGSize(width: 1024, height: 1024))).cgImage
            guard let cgImage = loaded else {
                debugLog("🧪 [영역 분류] 불러오기 실패 / \(id)")
                continue
            }
            let region = box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            let line: String = await Task.detached {
                let request = VNClassifyImageRequest()
                request.regionOfInterest = region
                do {
                    try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
                } catch {
                    return "실패 \(error.localizedDescription)"
                }
                let results = request.results ?? []
                let score = { (name: String) in results.first { $0.identifier == name }?.confidence ?? 0 }
                let top = results.sorted { $0.confidence > $1.confidence }.prefix(4)
                    .map { "\($0.identifier) \(String(format: "%.2f", $0.confidence))" }.joined(separator: ", ")
                let verdict = score("dog") > score("cat") ? "dog" : (score("cat") > score("dog") ? "cat" : "-")
                return "판단 \(verdict) / dog \(String(format: "%.2f", score("dog"))) cat \(String(format: "%.2f", score("cat"))) / 상위: \(top)"
            }.value
            debugLog("🧪 [영역 분류] \(line) / \(id)")
        }
        debugLog("🧪 [영역 분류] 끝")
    }
    #endif

    /// boundingBox는 Vision 정규화 좌표(원점 좌하단, 0~1) 기준
    private func crop(_ image: CGImage, to boundingBox: CGRect) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)

        let scale: CGFloat = 1.1
        let expandedWidth = boundingBox.width * scale
        let expandedHeight = boundingBox.height * scale
        let expandedX = boundingBox.minX - (expandedWidth - boundingBox.width) / 2
        let expandedY = boundingBox.minY - (expandedHeight - boundingBox.height) / 2

        let clampedX = max(0, expandedX)
        let clampedY = max(0, expandedY)
        let clampedWidth = min(expandedWidth, 1.0 - clampedX)
        let clampedHeight = min(expandedHeight, 1.0 - clampedY)

        let rect = CGRect(
            x: clampedX * width,
            y: (1.0 - clampedY - clampedHeight) * height,
            width: clampedWidth * width,
            height: clampedHeight * height
        )
        return image.cropping(to: rect)
    }

    private func bind() {
        input.sink { [weak self] input in
            guard let self else { return }
            Task { @MainActor in await self.handle(input) }
        }
        .store(in: &cancellables)
    }

    private func handle(_ input: Input) async {
        switch input {
        case .appear, .refresh:
            await loadPhotos()

        case .loadMore:
            await loadNextPage()

        case .more:
            if let album {
                onAction?(.options(album: album))
            } else {
                onAction?(.optionsFiltered(photos: photos))
            }

        case .dismiss:
            onAction?(.pop)

        case .switchTab(let tab):
            displayTab = tab

        case .tapMore(let sectionId):
            guard let album, let section = categorySections?.first(where: { $0.id == sectionId }) else { return }
            onAction?(.showFiltered(
                title: "\(section.title) · \(albumName)",
                photos: section.photos,
                sourceAlbumId: album.id
            ))

        case .enterSelectModeFromCategoryTab:
            displayTab = .date

        case .shareAll:
            onAction?(.share(photos: photos))

        case .shareSelected(let ids):
            let idSet = Set(ids)
            onAction?(.share(photos: photos.filter { idSet.contains($0.localIdentifier) }))

        case .selectItem(let id, let inSelectionMode):
            if let index = photoDetails.firstIndex(where: { $0.id == id }) {
                onAction?(.selectPhoto(photoDetails, index: index, inSelectionMode: inSelectionMode))
            }

        case .deleteSelected(let ids):
            // 동행자 영향 계산은 실제로 삭제를 누른 뒤(confirmDelete)에 한다
            showAlert(
                title: String(localized: "사진 삭제", bundle: .module),
                message: String(localized: "선택한 사진을 삭제할까요?", bundle: .module),
                buttons: [
                    AlertButtonConfig(title: String(localized: "이 앨범에서만 삭제", bundle: .module), style: .default) { [weak self] in
                        Task {
                            await self?.confirmDelete(ids: ids)
                        }
                    },
                    AlertButtonConfig(title: String(localized: "애플 사진 앱에서도 삭제", bundle: .module), style: .default) { [weak self] in
                        Task {
                            await self?.confirmDelete(ids: ids, deleteInLibrary: true)
                        }
                    },
                    AlertButtonConfig(title: String(localized: "취소", bundle: .module), style: .cancel, action: nil)
                ]
            )

        case .selectCoverCandidate(let id):
            guard let album else { return }
            onAction?(.previewCover(album: album, candidateId: id))

        case .tappedVideoAsCoverCandidate:
            showAlert(
                title: String(localized: "대표 사진으로 설정할 수 없어요", bundle: .module),
                message: String(localized: "영상은 대표 사진으로 선택할 수 없어요", bundle: .module),
                buttons: [
                    AlertButtonConfig(title: String(localized: "확인", bundle: .module), style: .default, action: nil)
                ]
            )

        case .excludeSelected(let ids):
            showAlert(
                title: String(localized: "다른 사람 인가요?", bundle: .module),
                message: String(localized: "선택한 사진을 앨범에서 제외하고, 다시 묶이지 않게 할게요", bundle: .module),
                buttons: [
                    AlertButtonConfig(title: String(localized: "취소", bundle: .module), style: .cancel, action: nil),
                    AlertButtonConfig(title: String(localized: "제외", bundle: .module), style: .destructive) { [weak self] in
                        Task { await self?.excludeSelected(ids: ids) }
                    }
                ]
            )
        }
    }

    private func loadNextPage() async {
        guard hasMorePhotos, !isLoadingPage, presetPhotos == nil, let album else { return }
        isLoadingPage = true
        defer { isLoadingPage = false }
        guard let page = try? await detailUseCase.fetchPhotos(by: album.id, offset: photos.count, limit: Self.pageSize) else { return }
        hasMorePhotos = page.count == Self.pageSize
        photos += page
        photoDetails += page.map { PhotoDetail(id: $0.localIdentifier, createdDate: $0.createdAt, photo: $0) }
    }

    private func loadPhotos() async {
        // 필터드 소스(분류순 더보기) — 실제 앨범이 아니라 미리 계산된 교집합을 그대로 퍼블리시만 한다
        if let presetPhotos {
            self.photos = presetPhotos
            self.photoDetails = presetPhotos.map {
                PhotoDetail(id: $0.localIdentifier, createdDate: $0.createdAt, photo: $0)
            }
            return
        }
        guard let album else { return }
        do {
            isLoading = true
            // 합치기 등으로 기간/이름이 바뀌었을 수 있어서 매번 최신으로 갱신
            var currentAlbum = album
            if let refreshed = try await detailUseCase.fetchAlbum(id: album.id) {
                currentAlbum = refreshed
                self.album = refreshed
                albumName = Self.computedAlbumName(for: refreshed)
                currentCoverId = refreshed.coverPhotoIdentifier
            }
            let loadStartedAt = Date()
            // 다시 읽을 때는 지금까지 본 만큼 읽어서 스크롤 위치가 튀지 않게 한다
            let loadCount = max(Self.pageSize, self.photos.count)
            let photos = try await detailUseCase.fetchPhotos(by: currentAlbum.id, offset: 0, limit: loadCount)
            hasMorePhotos = photos.count == loadCount
            debugLog("⏱️ [앨범 상세] 사진 \(photos.count)장 읽기 — \(String(format: "%.2f", Date().timeIntervalSince(loadStartedAt)))초")
            // 셀이 바로 얼굴 크롭을 요청하므로 사진 목록보다 먼저 채운다
            if isFaceAlbum {
                faceBoundingBoxes = try await detailUseCase.fetchFaceBoundingBoxes(albumId: currentAlbum.id)
            }
            #if DEBUG
            // 임시 확인용 — 반려동물 앨범의 동물 위치(로그는 Data 쪽에서 찍힘). 확인 끝나면 삭제
            if isAnimalAlbum {
                faceBoundingBoxes = try await detailUseCase.fetchAnimalBoundingBoxes(albumId: currentAlbum.id)
            }
            #endif
            // 날짜순 그리드를 먼저 보여주고 분류순은 그 뒤에 계산한다
            self.photos = photos
            self.photoDetails = photos.map {
                PhotoDetail(id: $0.localIdentifier, createdDate: $0.createdAt, photo: $0)
            }
            isLoading = false
            #if DEBUG
            if isAnimalAlbum { await logAnimalRegionClassification(boxes: faceBoundingBoxes) }  // 임시 확인용 — 확인 끝나면 삭제
            #endif

            if isTravelAlbum {
                let linkedFaceAlbums = try await detailUseCase.fetchLinkedFaceAlbums(albumId: currentAlbum.id)
                let linkedAnimalAlbums = try await detailUseCase.fetchLinkedAnimalAlbums(albumId: currentAlbum.id)
                let companions = Self.sortedCompanions(linkedFaceAlbums + linkedAnimalAlbums)
                travelerInfo = formatTravelerInfo(companions)
                let categoryStartedAt = Date()
                // 분류순은 여행 사진 전체가 필요해서 따로 한 번에 읽는다
                let (tripPhotos, memberships) = try await detailUseCase.fetchPhotosWithMemberships(albumId: currentAlbum.id)
                let sections = await loadCategorySections(tripPhotos: tripPhotos, companions: companions, memberships: memberships)
                categorySections = sections
                debugLog("⏱️ [앨범 상세] 분류순 계산 — \(String(format: "%.2f", Date().timeIntervalSince(categoryStartedAt)))초")

                // 다른 화면에서 지워져 이 여행에 사진이 0장이 된 동행자가 있으면 열 때마다 알린다
                let sectionIds = Set(sections.map(\.id))
                let emptiedCompanions = companions.filter { !sectionIds.contains($0.id) }
                if !emptiedCompanions.isEmpty {
                    promptDisconnect(emptiedCompanions: emptiedCompanions, names: companionNames(companions), albumId: currentAlbum.id, allLinkedIds: companions.map(\.id))
                }
            }
        } catch {
            isLoading = false
        }
    }

    /// 분류순 보기용 — 동행자별 줄 + 자연/음식/공간 줄을 이 여행 사진과의 교집합으로 계산(0장인 줄은 뺌)
    private func loadCategorySections(tripPhotos: [Photo], companions: [Album], memberships: [String: Set<UUID>]) async -> [AlbumDetailCategorySection] {
        // 여행 사진마다 속한 앨범 id로 교집합을 구한다 — 인물/카테고리 앨범 전체를 읽지 않는다
        func photosInTrip(of albumId: UUID) -> [Photo] {
            tripPhotos.filter { memberships[$0.localIdentifier]?.contains(albumId) == true }
        }

        var sections: [AlbumDetailCategorySection] = []
        let names = companionNames(companions)
        for companion in companions {
            let matched = photosInTrip(of: companion.id)
            guard !matched.isEmpty else { continue }
            sections.append(AlbumDetailCategorySection(id: companion.id, title: names[companion.id] ?? companion.displayName, photos: matched))
        }

        // 카테고리 앨범 이름은 로케일과 무관하게 규칙 파일의 한글 키 그대로다
        let categoryNames = ["자연", "음식", "공간"]
        if let categoryAlbums = try? await detailUseCase.fetchAll(from: "category") {
            for name in categoryNames {
                guard let categoryAlbum = categoryAlbums.first(where: { $0.displayName == name }) else { continue }
                let matched = photosInTrip(of: categoryAlbum.id)
                guard !matched.isEmpty else { continue }
                sections.append(AlbumDetailCategorySection(id: categoryAlbum.id, title: name, photos: matched))
            }
        }

        return sections
    }

    /// 자동 이름 "인물 39"의 번호 — 없으면 맨 뒤로
    private static func autoNumber(_ album: Album) -> Int {
        album.name.split(separator: " ").last.flatMap { Int($0) } ?? .max
    }

    /// 사람 먼저, 그 안에서는 전체 앨범 번호 순 — 열 때마다 같은 순서가 되게
    private static func sortedCompanions(_ companions: [Album]) -> [Album] {
        companions.sorted {
            ($0.from == "animal" ? 1 : 0, autoNumber($0)) < ($1.from == "animal" ? 1 : 0, autoNumber($1))
        }
    }

    /// 동행자 표시 이름 — 직접 지은 이름이 없으면 이 여행 안에서 사람/반려동물별로 1부터 다시 번호를 매긴다
    private func companionNames(_ companions: [Album]) -> [UUID: String] {
        var names: [UUID: String] = [:]
        var counts: [String: Int] = [:]
        for companion in Self.sortedCompanions(companions) {
            if companion.isRenamed {
                names[companion.id] = companion.displayName
                continue
            }
            let base = companion.from == "animal" ? String(localized: "반려동물", bundle: .module) : String(localized: "사람", bundle: .module)
            counts[companion.from, default: 0] += 1
            names[companion.id] = "\(base) \(counts[companion.from]!)"
        }
        return names
    }

    /// 삭제 확인 후 호출 — 동행자 영향이 있으면 한 번 더 확인받고, 없으면 바로 지운다
    private func confirmDelete(ids: [String], deleteInLibrary: Bool = false) async {
        guard let warning = await emptiedCompanionWarning(idsToDelete: ids) else {
            await deleteSelected(ids: ids, deleteInLibrary: deleteInLibrary)
            return
        }
        showAlert(
            title: String(localized: "동행자 연결 확인", bundle: .module),
            message: warning,
            buttons: [
                AlertButtonConfig(title: String(localized: "취소", bundle: .module), style: .cancel, action: nil),
                AlertButtonConfig(title: String(localized: "삭제", bundle: .module), style: .destructive) { [weak self] in
                    Task { await self?.deleteSelected(ids: ids, deleteInLibrary: deleteInLibrary) }
                }
            ]
        )
    }

    /// 분류순 더보기 화면에서, 이 삭제로 여행 사진이 0장이 되는 동행자가 있으면 경고 문구 반환
    private func emptiedCompanionWarning(idsToDelete: [String]) async -> String? {
        guard let sourceAlbumId = filteredSourceAlbumId,
              let tripPhotos = try? await detailUseCase.fetchPhotos(by: sourceAlbumId) else { return nil }

        let tripIds = Set(tripPhotos.map(\.localIdentifier))
        let remainingTripIds = tripIds.subtracting(idsToDelete)

        let faceAlbums = (try? await detailUseCase.fetchLinkedFaceAlbums(albumId: sourceAlbumId)) ?? []
        let animalAlbums = (try? await detailUseCase.fetchLinkedAnimalAlbums(albumId: sourceAlbumId)) ?? []

        let companions = faceAlbums + animalAlbums
        let names = companionNames(companions)
        var emptiedNames: [String] = []
        for companion in Self.sortedCompanions(companions) {
            guard let companionPhotos = try? await detailUseCase.fetchPhotos(by: companion.id) else { continue }
            let companionIds = Set(companionPhotos.map(\.localIdentifier))
            let hadPhotosInTrip = !companionIds.isDisjoint(with: tripIds)
            let hasPhotosAfter = !companionIds.isDisjoint(with: remainingTripIds)
            if hadPhotosInTrip && !hasPhotosAfter {
                emptiedNames.append(names[companion.id] ?? companion.displayName)
            }
        }

        guard !emptiedNames.isEmpty else { return nil }
        let namesText = emptiedNames.joined(separator: ", ")
        return String(localized: "\(namesText)님의 이 여행 마지막 사진이에요. 지우면 동행자 연결도 풀려요. 그래도 삭제할까요?", bundle: .module)
    }

    /// 사진이 0장인 동행자가 있을 때 "연결 끊을까요?" 확인
    private func promptDisconnect(emptiedCompanions: [Album], names: [UUID: String], albumId: UUID, allLinkedIds: [UUID]) {
        let namesText = emptiedCompanions.map { names[$0.id] ?? $0.displayName }.joined(separator: ", ")
        showAlert(
            title: String(localized: "동행자 연결 확인", bundle: .module),
            message: String(localized: "\(namesText)님의 사진이 이 여행에 없어요. 동행자 연결을 끊을까요?", bundle: .module),
            buttons: [
                AlertButtonConfig(title: String(localized: "유지", bundle: .module), style: .cancel, action: nil),
                AlertButtonConfig(title: String(localized: "연결 끊기", bundle: .module), style: .destructive) { [weak self] in
                    Task {
                        await self?.disconnectCompanions(emptiedCompanions.map(\.id), albumId: albumId, allLinkedIds: allLinkedIds)
                    }
                }
            ]
        )
    }

    private func disconnectCompanions(_ idsToRemove: [UUID], albumId: UUID, allLinkedIds: [UUID]) async {
        let removeSet = Set(idsToRemove)
        let keptIds = allLinkedIds.filter { !removeSet.contains($0) }
        try? await detailUseCase.updateLinkedTravelerAlbums(albumId: albumId, albumIds: keptIds)
        let linkedFaceAlbums = (try? await detailUseCase.fetchLinkedFaceAlbums(albumId: albumId)) ?? []
        let linkedAnimalAlbums = (try? await detailUseCase.fetchLinkedAnimalAlbums(albumId: albumId)) ?? []
        travelerInfo = formatTravelerInfo(linkedFaceAlbums + linkedAnimalAlbums)
    }

    /// 여행 동행자 문구("A와 B의 여행")와 인원 수 — 이름 없으면 "사람"/"반려동물", 당일치기면 "나들이"
    private func formatTravelerInfo(_ linkedAlbums: [Album]) -> TravelerInfo? {
        guard !linkedAlbums.isEmpty else { return nil }

        let names = linkedAlbums.map { album -> String in
            if album.isRenamed { return album.displayName }
            return album.from == "animal" ? String(localized: "반려동물", bundle: .module) : String(localized: "사람", bundle: .module)
        }
        let suffix = tripSuffix

        let name: String
        if names.count > 1 {
            let joinedPrefix = names.dropLast()
                .map { String(localized: "\($0)\($0.josa ? "과" : "와")", bundle: .module) }
                .joined(separator: " ")
            name = String(localized: "\(joinedPrefix) \(names.last!)의 \(suffix)", bundle: .module)
        } else {
            name = String(localized: "\(names[0])의 \(suffix)", bundle: .module)
        }

        return TravelerInfo(name: name, count: names.count)
    }

    private func deleteSelected(ids: [String], deleteInLibrary: Bool = false) async {
        guard let albumId = effectiveAlbumId else { return }
        do {
            isLoading = true
            try await detailUseCase.deletePhotos(ids, albumId: albumId, deleteInLibrary: deleteInLibrary)
            // 여행 앨범에서 사진을 지웠을 때, 연결된 얼굴/동물 앨범의 사진이 하나도 안 남았으면 그 연결도 같이 해제한다
            if isTravelAlbum {
                try await detailUseCase.pruneLinkedFaceAlbums(albumId: albumId)
                try await detailUseCase.pruneLinkedAnimalAlbums(albumId: albumId)
            }
            await reloadAfterMutation(removing: ids)
            isLoading = false
        } catch {
            isLoading = false
        }
    }

    /// 삭제/제외 뒤 갱신 — 실제 앨범은 재조회, 분류순 더보기 화면은 목록이 고정이라 직접 뺀다
    private func reloadAfterMutation(removing ids: [String]) async {
        guard presetPhotos != nil else {
            await loadPhotos()
            return
        }
        let idSet = Set(ids)
        photos.removeAll { idSet.contains($0.localIdentifier) }
        photoDetails = photos.map { PhotoDetail(id: $0.localIdentifier, createdDate: $0.createdAt, photo: $0) }
    }

    private func changeName(name: String) async {
        guard var album else { return }
        do {
            isLoading = true
            try await detailUseCase.editAlbumName(new: name, id: album.id)
            albumName = name
            // 다음에 이름 변경 시트를 열 때 방금 저장한 이름이 보이게 갱신
            album.displayName = name
            album.isRenamed = true
            self.album = album
            isLoading = false
        } catch {
            isLoading = false
        }
    }

    private func setCoverPhoto(id: String) async {
        guard var album else { return }
        do {
            try await detailUseCase.updateCoverPhoto(id: album.id, identifier: id)
            album.coverPhotoIdentifier = id
            self.album = album
            currentCoverId = id
        } catch {}
    }

    private func deleteAlbum() {
        guard let album else { return }
        isLoading = true
        Task {
            do {
                try await detailUseCase.deleteAlbum(album)
                isLoading = false
                onAction?(.pop)
            } catch {
                isLoading = false
                showAlert(
                    title: String(localized: "앨범 삭제 실패", bundle: .module),
                    message: String(localized: "앨범을 삭제하지 못했어요. 다시 시도해주세요", bundle: .module),
                    buttons: [AlertButtonConfig(title: String(localized: "확인", bundle: .module), style: .default, action: {})]
                )
            }
        }
    }

    private func excludeSelected(ids: [String]) async {
        guard let albumId = effectiveAlbumId else { return }
        do {
            isLoading = true
            for id in ids {
                if isAnimalAlbum {
                    try await detailUseCase.excludeAnimalPhoto(id, fromAlbumId: albumId)
                } else {
                    try await detailUseCase.excludePhoto(id, fromAlbumId: albumId)
                }
            }
            await reloadAfterMutation(removing: ids)
            isLoading = false
        } catch {
            isLoading = false
        }
    }

    private func mergeAlbums(targetAlbumIds: [UUID]) async {
        guard let album else { return }
        do {
            isLoading = true
            for targetId in targetAlbumIds {
                if isTravelAlbum {
                    try await detailUseCase.mergeTravelAlbums(sourceId: album.id, targetId: targetId)
                } else if isAnimalAlbum {
                    try await detailUseCase.mergeAnimalAlbums(sourceId: album.id, targetId: targetId)
                } else {
                    try await detailUseCase.mergeAlbums(sourceId: album.id, targetId: targetId)
                }
            }
            await loadPhotos()
            isLoading = false
        } catch {
            isLoading = false
        }
    }

    private func splitAlbum(clusterIds: [UUID]) async {
        guard let album else { return }
        do {
            isLoading = true
            if isAnimalAlbum {
                try await detailUseCase.splitAnimalAlbum(albumId: album.id, clusterIds: clusterIds)
            } else {
                try await detailUseCase.splitAlbum(albumId: album.id, clusterIds: clusterIds)
            }
            await loadPhotos()
            isLoading = false
        } catch {
            isLoading = false
        }
    }
}

extension AlbumDetailViewModel: ImageLoadable {}

/// 얼굴 앨범 디버깅용: 전체 사진 대신 얼굴 크롭 이미지를 반환하는 로더
struct FaceAlbumImageLoader: ImageLoadable {
    private let viewModel: AlbumDetailViewModel

    init(viewModel: AlbumDetailViewModel) {
        self.viewModel = viewModel
    }

    func loadImage(id: String, size: CGSize) async -> UIImage? {
        await viewModel.loadFaceImage(id: id, size: size)
    }
}

extension AlbumDetailViewModel: AlbumDetailViewModelDelegate {
    func save(name: String) {
        Task { await changeName(name: name) }
    }

    func deleteAlert() {
        showAlert(
            title: String(localized: "앨범 삭제", bundle: .module),
            message: String(localized: "앨범을 삭제 할까요?\n사진은 삭제하지 않아요", bundle: .module),
            buttons: [
                AlertButtonConfig(title: String(localized: "취소", bundle: .module), style: .default, action: {}),
                AlertButtonConfig(title: String(localized: "삭제", bundle: .module), style: .destructive, action: { self.deleteAlbum() })
            ]
        )
    }

    func changeMode(_ mode: AlbumDetailPageMode) {
        self.selectionMode = mode
    }

    func mergeTapped() {
        Task { [weak self] in
            guard let self, let album else { return }
            do {
                let candidates: [AlbumMergeCandidate]
                if isTravelAlbum {
                    candidates = try await detailUseCase.fetchOtherTravelAlbums(excluding: album.id)
                } else if isAnimalAlbum {
                    candidates = try await detailUseCase.fetchOtherAnimalAlbums(excluding: album.id)
                } else {
                    candidates = try await detailUseCase.fetchOtherFaceAlbums(excluding: album.id)
                }
                onAction?(.pickMergeTarget(candidates: candidates, isTravel: isTravelAlbum, currentAlbum: album))
            } catch {}
        }
    }

    func mergeInto(albumIds: [UUID]) {
        Task { await mergeAlbums(targetAlbumIds: albumIds) }
    }

    func splitTapped() {
        Task { [weak self] in
            guard let self, let album else { return }
            do {
                let clusters = isAnimalAlbum
                    ? try await detailUseCase.fetchAnimalClusters(albumId: album.id)
                    : try await detailUseCase.fetchClusters(albumId: album.id)
                onAction?(.pickSplitClusters(clusters: clusters))
            } catch {}
        }
    }

    func splitInto(clusterIds: [UUID]) {
        Task { await splitAlbum(clusterIds: clusterIds) }
    }

    func travelerManagementTapped() {
        Task { [weak self] in
            guard let self, let album else { return }
            do {
                let (travelers, others) = try await detailUseCase.fetchTravelerManagementCandidates(albumId: album.id)
                onAction?(.pickTravelerManagement(travelers: travelers, others: others))
            } catch {}
        }
    }

    func saveTravelerManagement(travelerIds: [UUID]) {
        Task { [weak self] in
            guard let self, let album else { return }
            do {
                try await detailUseCase.updateLinkedTravelerAlbums(albumId: album.id, albumIds: travelerIds)
                let linkedFaceAlbums = try await detailUseCase.fetchLinkedFaceAlbums(albumId: album.id)
                let linkedAnimalAlbums = try await detailUseCase.fetchLinkedAnimalAlbums(albumId: album.id)
                travelerInfo = formatTravelerInfo(linkedFaceAlbums + linkedAnimalAlbums)
            } catch {}
        }
    }

    func refreshAfterPhotosAdded() {
        send(.refresh)
    }

    func setCover(id: String) {
        Task { await setCoverPhoto(id: id) }
    }

    func shareAllTapped() {
        send(.shareAll)
    }
}
