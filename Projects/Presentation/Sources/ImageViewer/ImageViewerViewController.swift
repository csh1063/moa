//
//  ImageViewerViewController.swift
//  Presentation
//
//  Created by sanghyeon on 5/7/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import SnapKit
import Combine
import Domain

final class ImageViewerViewController: UIViewController {

    private let viewModel: ImageViewerViewModel
    private var showOverlay = true
    private var cancellables = Set<AnyCancellable>()
    private var currentIndex: Int
    private var beganY: CGFloat = 0
    private var hasScrolledToInitialIndex = false
    /// 연사 뷰어를 띄울 때 쓰는 전환 — transitioningDelegate는 weak라 여기서 붙잡아 둔다
    private let burstTransition = BurstViewerTransition()

    // MARK: - UI

    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.isPagingEnabled = true
        cv.showsHorizontalScrollIndicator = false
        cv.backgroundColor = .black
        cv.dataSource = self
        cv.delegate = self
        cv.register(ImageViewerCell.self, forCellWithReuseIdentifier: ImageViewerCell.identifier)
        cv.register(VideoViewerCell.self, forCellWithReuseIdentifier: VideoViewerCell.identifier)
        cv.contentInsetAdjustmentBehavior = .never
        return cv
    }()

    private let dismissButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(named: "lucide_x", in: .module, with: nil), for: .normal)
        button.tintColor = .white
        button.layer.cornerRadius = 20
        button.clipsToBounds = true
        return button
    }()

    /// 체크 그림 원본이 18pt라 작아 보여서 키워 그린다 — 누르는 영역은 닫기 버튼과 같은 40pt
    private static let checkIconSize: CGFloat = 28

    private static func checkIcon(_ name: String) -> UIImage? {
        UIImage(named: name, in: .module, with: nil).map { icon in
            UIGraphicsImageRenderer(size: CGSize(width: checkIconSize, height: checkIconSize))
                .image { _ in icon.draw(in: CGRect(x: 0, y: 0, width: checkIconSize, height: checkIconSize)) }
                .withRenderingMode(.alwaysTemplate)
        }
    }

    private let checkButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(ImageViewerViewController.checkIcon("lucide_circle"), for: .normal)
        button.tintColor = .white
        button.isHidden = true
        return button
    }()

    /// 삭제를 처리해 줄 화면에서 열었을 때만 — 닫기 버튼과 같은 모양으로 오른쪽 끝에
    private let deleteButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(named: "lucide_trash_2", in: .module, with: nil), for: .normal)
        button.tintColor = .white
        button.layer.cornerRadius = 20
        button.clipsToBounds = true
        return button
    }()

    /// 연사 대표 사진일 때만 보이는 "연사 N장" — 누르면 묶음 전체를 같은 뷰어로 연다
    private let burstButton: UIButton = {
        var config = UIButton.Configuration.filled()
        // 아이콘 원본이 24pt라 글자(13pt)에 맞게 16pt로 줄인다
        config.image = UIImage(named: "lucide_layers_horizontal", in: .module, with: nil).map { icon in
            UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16))
                .image { _ in icon.draw(in: CGRect(x: 0, y: 0, width: 16, height: 16)) }
                .withRenderingMode(.alwaysTemplate)
        }
        config.imagePadding = 6
        config.baseForegroundColor = .white
        config.baseBackgroundColor = UIColor.black.withAlphaComponent(0.4)
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        let button = UIButton(configuration: config)
        button.isHidden = true
        return button
    }()

    private let topBarView = UIView()
    /// 연사 묶음 뷰어에서만 — 아래 미리보기 띠
    private lazy var thumbnailStripView: ImageViewerThumbnailStripView? = viewModel.showsThumbnailStrip
        ? ImageViewerThumbnailStripView(ids: viewModel.photoDetails.map(\.id), selectedIndex: currentIndex) { [weak viewModel] id, size, onImage in
            viewModel?.loadThumbnail(id: id, size: size, onImage: onImage)
        }
        : nil
    private lazy var bottomInfoView: UIVisualEffectView = makeBottomInfoView()

    private let dateLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 17, weight: .semibold)
        label.textColor = .white
        return label
    }()

    private let albumBadge = UIView()
    private let albumBadgeLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = Theme.primary
        return label
    }()
    private let locationIcon = UIImageView()
    private let locationLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 14, weight: .regular)
        return label
    }()

    private let label: UILabel = {
        let label = UILabel()
        label.numberOfLines = 0
        label.font = UIFont.systemFont(ofSize: 16)
        label.textColor = .white
        label.isHidden = true
        return label
    }()

    // MARK: - Init

    init(viewModel: ImageViewerViewModel) {
        self.viewModel = viewModel
        self.currentIndex = viewModel.currentIndex
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.viewerBackground
        setupViews()
        bind()
        updateCheckButton(selectedIdentifiers: viewModel.selectedIdentifiers)
        viewModel.send(.appear)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        AnalyticsTracker.shared.logScreenView("사진 뷰어")
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 화면을 닫는 동안(스와이프-다운/X 버튼) 재생 중이던 영상 소리가 계속 나는 걸 막는다
        let currentIndexPath = IndexPath(item: currentIndex, section: 0)
        (collectionView.cellForItem(at: currentIndexPath) as? VideoViewerCell)?.pause()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // bounds가 정해진 뒤 최초 1회만 시작 위치로 스크롤한다
        guard !hasScrolledToInitialIndex, collectionView.bounds.width > 0 else { return }
        hasScrolledToInitialIndex = true
        scrollToInitialIndex()
    }

    // MARK: - Setup

    private func setupViews() {
        view.addSubview(collectionView)

        view.addSubview(topBarView)
        topBarView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(100)
        }

        let topGradient = CAGradientLayer()
        topGradient.colors = [UIColor.black.withAlphaComponent(0.5).cgColor, UIColor.clear.cgColor]
        topGradient.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 100)
        topBarView.layer.insertSublayer(topGradient, at: 0)

        let buttonCoverView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        buttonCoverView.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
        buttonCoverView.isUserInteractionEnabled = false
        buttonCoverView.layer.cornerRadius = 20
        buttonCoverView.clipsToBounds = true
        topBarView.addSubview(buttonCoverView)
        topBarView.addSubview(dismissButton)
        topBarView.addSubview(checkButton)
        topBarView.addSubview(burstButton)

        buttonCoverView.snp.makeConstraints { make in make.edges.equalTo(dismissButton) }

        if viewModel.canDelete {
            let deleteCoverView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
            deleteCoverView.isUserInteractionEnabled = false
            deleteCoverView.layer.cornerRadius = 20
            deleteCoverView.clipsToBounds = true
            topBarView.addSubview(deleteCoverView)
            topBarView.addSubview(deleteButton)
            deleteButton.snp.makeConstraints { make in
                make.trailing.equalToSuperview().inset(16)
                make.centerY.equalTo(dismissButton)
                make.width.height.equalTo(40)
            }
            deleteCoverView.snp.makeConstraints { make in make.edges.equalTo(deleteButton) }
        }

        dismissButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().inset(16)
            make.top.equalTo(view.safeAreaLayoutGuide).offset(8)
            make.width.height.equalTo(40)
        }
        checkButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(16)
            make.centerY.equalTo(dismissButton)
            make.width.height.equalTo(40)
        }

        burstButton.snp.makeConstraints { make in
            make.centerY.equalTo(dismissButton)
            // 오른쪽 끝은 선택 모드면 체크 버튼, 삭제 가능하면 휴지통이 쓴다
            if viewModel.isSelectionMode {
                make.trailing.equalTo(checkButton.snp.leading).offset(-8)
            } else if viewModel.canDelete {
                make.trailing.equalTo(deleteButton.snp.leading).offset(-8)
            } else {
                make.trailing.equalToSuperview().inset(16)
            }
        }

        view.addSubview(bottomInfoView)
        bottomInfoView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(16)
            make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-8)
            make.height.equalTo(96)
        }

        if let thumbnailStripView {
            // 묶음은 날짜·위치가 다 같아서 정보는 맨 아래, 띠는 그 위, 사진은 띠 위 남은 영역에 맞춘다
            view.addSubview(thumbnailStripView)
            thumbnailStripView.snp.makeConstraints { make in
                make.leading.trailing.equalToSuperview()
                make.bottom.equalTo(bottomInfoView.snp.top).offset(-12)
                make.height.equalTo(ImageViewerThumbnailStripView.thumbnailSize)
            }
            // 위는 상단바 아래부터 — 사진은 상단바와 띠 사이 영역에 비율 유지로 맞춰진다
            collectionView.snp.makeConstraints { make in
                make.top.equalTo(topBarView.snp.bottom)
                make.leading.trailing.equalToSuperview()
                make.bottom.equalTo(thumbnailStripView.snp.top).offset(-12)
            }
        } else {
            collectionView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        }

        view.addSubview(label)
        label.snp.makeConstraints { make in
            make.top.equalTo(100)
            make.leading.trailing.equalToSuperview().inset(20)
        }
    }

    private func scrollToInitialIndex() {
        collectionView.scrollToItem(at: IndexPath(item: currentIndex, section: 0), at: .centeredHorizontally, animated: false)
    }

    private func bind() {
        let output = viewModel.transform()

        output.currentPhoto
            .receive(on: DispatchQueue.main)
            .sink { [weak self] photoDetail in
                if let photoDetail { self?.updateInfo(with: photoDetail) }
            }
            .store(in: &cancellables)

        output.mediaKindsResolved
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                for indexPath in collectionView.indexPathsForVisibleItems {
                    guard let imageCell = collectionView.cellForItem(at: indexPath) as? ImageViewerCell else { continue }
                    attachLivePhotoIfNeeded(to: imageCell, index: indexPath.item)
                }
            }
            .store(in: &cancellables)

        output.burstFrameCount
            .receive(on: DispatchQueue.main)
            .sink { [weak self] count in
                guard let self else { return }
                burstButton.isHidden = count == 0
                var title = AttributedString(String(localized: "연사 \(count)장", bundle: .module))
                title.font = .systemFont(ofSize: 13, weight: .semibold)
                burstButton.configuration?.attributedTitle = title
            }
            .store(in: &cancellables)

        burstButton.publisher(for: .touchUpInside)
            .sink { [weak self] _ in
                guard let self, let burstViewModel = viewModel.makeBurstViewerViewModel() else { return }
                let burstViewer = ImageViewerViewController(viewModel: burstViewModel)
                // 아래 뷰어를 남겨 둬야 사진이 줄어드는 전환이 이어져 보인다
                burstViewer.modalPresentationStyle = .overFullScreen
                burstViewer.transitioningDelegate = burstTransition
                present(burstViewer, animated: true)
            }
            .store(in: &cancellables)

        // 띠를 문지르는 동안에도 계속 불린다 — 큰 사진이 따라 넘어가며 플립북처럼 보인다
        thumbnailStripView?.onSelect = { [weak self] index in
            guard let self else { return }
            collectionView.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: false)
            moveToPage(index)
        }

        output.selectedIdentifiers
            .receive(on: DispatchQueue.main)
            .sink { [weak self] identifiers in
                self?.updateCheckButton(selectedIdentifiers: identifiers)
            }
            .store(in: &cancellables)

        dismissButton.publisher(for: .touchUpInside)
            .sink { [weak self] _ in self?.dismiss(animated: true) }
            .store(in: &cancellables)

        deleteButton.publisher(for: .touchUpInside)
            .sink { [weak self] _ in self?.viewModel.send(.requestDelete) }
            .store(in: &cancellables)

        output.photoRemoved
            .receive(on: DispatchQueue.main)
            .sink { [weak self] index in
                guard let self else { return }
                guard let index else {
                    dismiss(animated: true)
                    return
                }
                (collectionView.cellForItem(at: IndexPath(item: currentIndex, section: 0)) as? VideoViewerCell)?.pause()
                collectionView.performBatchUpdates {
                    self.collectionView.deleteItems(at: [IndexPath(item: index, section: 0)])
                }
                currentIndex = viewModel.currentIndex
                collectionView.scrollToItem(at: IndexPath(item: currentIndex, section: 0), at: .centeredHorizontally, animated: false)
            }
            .store(in: &cancellables)

        checkButton.publisher(for: .touchUpInside)
            .sink { [weak self] _ in
                guard let self else { return }
                let currentId = viewModel.photoDetails[currentIndex].id
                viewModel.send(.toggleSelection(id: currentId))
            }
            .store(in: &cancellables)

        let tap = UITapGestureRecognizer()
        tap.cancelsTouchesInView = false
        tap.delegate = self
        collectionView.addGestureRecognizer(tap)
        tap.eventPublisher
            .sink { [weak self] _ in
                guard let self else { return }
                showOverlay.toggle()
                UIView.animate(withDuration: 0.2) {
                    let alpha: CGFloat = self.showOverlay ? 1 : 0
                    self.topBarView.alpha = alpha
                    self.bottomInfoView.alpha = alpha
                    self.bottomInfoView.transform = CGAffineTransform(translationX: 0, y: self.showOverlay ? 0 : 20)
                }
                currentVideoCell()?.setControlsHidden(!showOverlay, animated: true)
            }
            .store(in: &cancellables)

        let pan = UIPanGestureRecognizer()
        pan.cancelsTouchesInView = false
        pan.delegate = self
        collectionView.addGestureRecognizer(pan)
        pan.eventPublisher
            .sink { [weak self] gesture in
                guard let self else { return }
                switch gesture.state {
                case .began:
                    beganY = gesture.location(in: view).y
                case .ended:
                    let after = gesture.location(in: view).y
                    if after > beganY + 200 || gesture.velocity(in: view).y > 1000 {
                        dismiss(animated: true)
                    }
                default: break
                }
            }
            .store(in: &cancellables)
    }

    private func currentVideoCell() -> VideoViewerCell? {
        collectionView.cellForItem(at: IndexPath(item: currentIndex, section: 0)) as? VideoViewerCell
    }

    // MARK: - Transition (BurstViewerTransition)

    /// 지금 보고 있는 사진의 이미지 뷰 — 이미지가 아직 없으면 nil(그땐 전환이 페이드만 된다)
    var transitionImageView: UIImageView? {
        guard let cell = collectionView.cellForItem(at: IndexPath(item: currentIndex, section: 0)) as? ImageViewerCell,
              cell.imageView.image != nil else { return nil }
        return cell.imageView
    }

    /// 이 뷰어의 사진 영역에 비율 유지로 맞췄을 때 사진이 놓일 자리(container 좌표)
    func transitionImageFrame(for imageSize: CGSize, in container: UIView) -> CGRect {
        let area = collectionView.convert(collectionView.bounds, to: container)
        guard imageSize.width > 0, imageSize.height > 0 else { return area }
        let scale = min(area.width / imageSize.width, area.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    func setImageAreaHidden(_ hidden: Bool) {
        collectionView.alpha = hidden ? 0 : 1
    }

    func setThumbnailStripOffscreen(_ offscreen: Bool) {
        thumbnailStripView?.alpha = offscreen ? 0 : 1
        thumbnailStripView?.transform = offscreen ? CGAffineTransform(translationX: 0, y: 40) : .identity
    }

    // MARK: - Check Button

    private func updateCheckButton(selectedIdentifiers: Set<String>) {
        checkButton.isHidden = !viewModel.isSelectionMode
        guard viewModel.isSelectionMode else { return }

        let currentId = viewModel.photoDetails[safe: currentIndex]?.id ?? ""
        let isSelected = selectedIdentifiers.contains(currentId)
        let imageName = isSelected ? "lucide_circle_check" : "lucide_circle"
        checkButton.setImage(Self.checkIcon(imageName), for: .normal)
        checkButton.tintColor = isSelected ? Theme.primary : .white
    }

    // MARK: - Info

    private func updateInfo(with photoDetail: PhotoDetail) {
        let formatter = DateFormatter()
        formatter.dateFormat = String(localized: "yyyy년 M월 d일", bundle: .module)
        formatter.locale = Locale(identifier: "ko_KR")
        dateLabel.text = photoDetail.createdDate.map { formatter.string(from: $0) } ?? String(localized: "날짜 정보 없음", bundle: .module)

        if let photo = photoDetail.photo {
            albumBadge.isHidden = true
            let components = [photo.address?.country, photo.address?.administrativeArea, photo.address?.locality, photo.address?.subLocality]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .reduce(into: [String]()) { result, value in
                    if !result.contains(value) { result.append(value) }
                }

            if components.isEmpty {
                locationIcon.image = UIImage(named: "lucide_map_pin_off", in: .module, with: nil)
                locationIcon.tintColor = .white.withAlphaComponent(0.72)
                locationLabel.text = String(localized: "위치 정보 없음", bundle: .module)
                locationLabel.textColor = .white.withAlphaComponent(0.82)
            } else {
                locationIcon.image = UIImage(named: "lucide_map_pin", in: .module, with: nil)
                locationIcon.tintColor = Theme.secondary
                locationLabel.text = components.joined(separator: " ")
                locationLabel.textColor = .white.withAlphaComponent(0.92)
            }
            label.isHidden = true
        } else {
            label.isHidden = true
            albumBadge.isHidden = false
            albumBadgeLabel.text = String(localized: "미분석", bundle: .module)
            locationIcon.image = UIImage(named: "lucide_map_pin_off", in: .module, with: nil)
            locationIcon.tintColor = .white.withAlphaComponent(0.72)
            locationLabel.text = String(localized: "아직 분석하지 않은 사진이에요", bundle: .module)
            locationLabel.textColor = .white.withAlphaComponent(0.82)
        }
    }

    private func makeBottomInfoView() -> UIVisualEffectView {
        let container = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        container.layer.cornerRadius = 22
        container.layer.borderWidth = 1
        container.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        container.clipsToBounds = true

        albumBadge.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        albumBadge.layer.cornerRadius = 13
        albumBadge.addSubview(albumBadgeLabel)
        albumBadgeLabel.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview().inset(6)
            make.leading.trailing.equalToSuperview().inset(10)
        }

        let topRow = UIStackView(arrangedSubviews: [dateLabel, albumBadge])
        topRow.axis = .horizontal
        topRow.alignment = .center
        topRow.distribution = .equalSpacing

        locationIcon.contentMode = .scaleAspectFit
        locationIcon.snp.makeConstraints { make in make.width.height.equalTo(16) }

        let locationRow = UIStackView(arrangedSubviews: [locationIcon, locationLabel])
        locationRow.axis = .horizontal
        locationRow.spacing = 8
        locationRow.alignment = .center

        let stack = UIStackView(arrangedSubviews: [topRow, locationRow])
        stack.axis = .vertical
        stack.spacing = 14

        container.contentView.addSubview(stack)
        stack.snp.makeConstraints { make in make.edges.equalToSuperview().inset(18) }

        return container
    }
}

// MARK: - UICollectionViewDataSource

extension ImageViewerViewController: UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        viewModel.photoDetails.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let photoDetail = viewModel.photoDetails[indexPath.item]

        if photoDetail.isVideo {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: VideoViewerCell.identifier, for: indexPath)
            if let videoCell = cell as? VideoViewerCell {
                videoCell.currentPhotoId = photoDetail.id
                // 포스터는 저화질 → 최대 해상도, 재생용 아이템은 따로 비동기로 불러온다
                viewModel.loadImageProgressive(id: photoDetail.id, size: collectionView.bounds.size) { [weak videoCell] poster, _ in
                    guard let videoCell, videoCell.currentPhotoId == photoDetail.id else { return }
                    videoCell.configure(poster: poster)
                    videoCell.setControlsHidden(!self.showOverlay, animated: false)
                }
                Task {
                    let playerItem = await viewModel.loadVideoPlayerItem(id: photoDetail.id)
                    await MainActor.run {
                        guard videoCell.currentPhotoId == photoDetail.id else { return }
                        videoCell.setPlayerItem(playerItem)
                    }
                }
            }
            return cell
        }

        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ImageViewerCell.identifier, for: indexPath)
        if let imageCell = cell as? ImageViewerCell {
            imageCell.currentPhotoId = photoDetail.id
            imageCell.imageLoadTask = viewModel.loadViewerImage(id: photoDetail.id, size: collectionView.bounds.size) { [weak imageCell] image, _ in
                guard let imageCell, imageCell.currentPhotoId == photoDetail.id else { return }
                imageCell.configure(image: image)
            }
            attachLivePhotoIfNeeded(to: imageCell, index: indexPath.item)
        }
        return cell
    }

    /// 라이브면 정지 사진 위에 라이브를 얹는다 — 길게 누르면 재생(PHLivePhotoView 기본 제스처)
    private func attachLivePhotoIfNeeded(to imageCell: ImageViewerCell, index: Int) {
        guard viewModel.mediaKind(at: index) == .live, !imageCell.hasLivePhoto else { return }
        let id = viewModel.photoDetails[index].id
        Task { [weak imageCell, viewModel] in
            let livePhoto = await viewModel.loadLivePhoto(id: id)
            guard let imageCell, imageCell.currentPhotoId == id else { return }
            imageCell.setLivePhoto(livePhoto)
        }
    }
}

// MARK: - UICollectionViewDelegateFlowLayout

extension ImageViewerViewController: UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        collectionView.bounds.size
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        let page = Int(scrollView.contentOffset.x / scrollView.bounds.width)
        moveToPage(page)
        thumbnailStripView?.select(index: currentIndex, animated: true)
    }

    /// 스와이프로 넘기거나 미리보기 띠를 눌러 다른 사진으로 갔을 때
    private func moveToPage(_ page: Int) {
        guard page != currentIndex else { return }
        // 스와이프로 다음 항목으로 넘어갈 때, 재생 중이던 영상이 화면 밖에서도 계속 도는 걸 막는다
        let previousIndexPath = IndexPath(item: currentIndex, section: 0)
        (collectionView.cellForItem(at: previousIndexPath) as? VideoViewerCell)?.pause()

        currentIndex = page
        viewModel.send(.pageChanged(page))
        updateCheckButton(selectedIdentifiers: viewModel.selectedIdentifiers)
    }
}

// MARK: - UIGestureRecognizerDelegate

extension ImageViewerViewController: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: view)
        return abs(velocity.y) > abs(velocity.x)
    }

    // 재생/일시정지 버튼을 탭한 건 오버레이 토글(tap)이 아니라 버튼 자신의 액션으로만 처리한다
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer is UITapGestureRecognizer else { return true }
        return !(touch.view is UIButton || touch.view is UISlider)
    }
}

// MARK: - Array safe subscript

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
