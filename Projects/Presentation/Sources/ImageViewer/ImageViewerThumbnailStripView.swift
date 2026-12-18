//
//  ImageViewerThumbnailStripView.swift
//  Presentation
//
//  Created by sanghyeon on 12/15/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import SnapKit

/// 뷰어 아래 가로 미리보기 띠(사진 앱 연사 화면 방식)
/// 선택 상자는 가운데 고정, 띠를 문지르면 가운데 온 사진이 바로바로 선택되고, 놓으면 가장 가까운 사진에 맞춰 멈춘다
final class ImageViewerThumbnailStripView: UIView {

    static let thumbnailSize: CGFloat = 56
    private static let spacing: CGFloat = 4
    private static var pitch: CGFloat { thumbnailSize + spacing }

    /// 사용자가 띠를 문지르거나 썸네일을 눌러 선택이 바뀔 때 — 코드로 맞출 때(select)는 부르지 않는다
    var onSelect: ((Int) -> Void)?

    private let ids: [String]
    private let loadThumbnail: (String, CGSize, @escaping (UIImage?) -> Void) -> Void
    private var selectedIndex: Int
    /// 손으로 움직이는 중에만 가운데 사진을 선택으로 알린다 — 코드로 스크롤할 때 되돌아 알리지 않게
    private var isUserScrolling = false

    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: Self.thumbnailSize, height: Self.thumbnailSize)
        layout.minimumLineSpacing = Self.spacing
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.backgroundColor = .clear
        cv.showsHorizontalScrollIndicator = false
        cv.decelerationRate = .fast
        cv.dataSource = self
        cv.delegate = self
        cv.register(ThumbnailCell.self, forCellWithReuseIdentifier: ThumbnailCell.identifier)
        return cv
    }()

    private let selectionBox: UIView = {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.layer.borderColor = UIColor.white.cgColor
        view.layer.borderWidth = 2
        view.layer.cornerRadius = 8
        return view
    }()

    init(ids: [String], selectedIndex: Int, loadThumbnail: @escaping (String, CGSize, @escaping (UIImage?) -> Void) -> Void) {
        self.ids = ids
        self.selectedIndex = selectedIndex
        self.loadThumbnail = loadThumbnail
        super.init(frame: .zero)
        addSubview(collectionView)
        addSubview(selectionBox)
        collectionView.snp.makeConstraints { $0.edges.equalToSuperview() }
        selectionBox.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(Self.thumbnailSize + Self.spacing)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 양 끝 사진도 가운데 상자까지 올 수 있게 좌우 여백을 띠 너비의 절반으로
        let inset = max(0, (bounds.width - Self.thumbnailSize) / 2)
        guard collectionView.contentInset.left != inset else { return }
        collectionView.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        collectionView.setContentOffset(CGPoint(x: offsetX(for: selectedIndex), y: 0), animated: false)
    }

    /// 큰 사진을 넘겼을 때 띠를 맞춘다
    func select(index: Int, animated: Bool) {
        guard ids.indices.contains(index), !isUserScrolling else { return }
        selectedIndex = index
        collectionView.setContentOffset(CGPoint(x: offsetX(for: index), y: 0), animated: animated)
    }

    // MARK: - 위치 계산

    private func offsetX(for index: Int) -> CGFloat {
        CGFloat(index) * Self.pitch - collectionView.contentInset.left
    }

    private func nearestIndex(toOffsetX x: CGFloat) -> Int {
        let raw = Int(((x + collectionView.contentInset.left) / Self.pitch).rounded())
        return min(max(raw, 0), ids.count - 1)
    }

    private func notifyIfChanged(_ index: Int) {
        guard index != selectedIndex else { return }
        selectedIndex = index
        onSelect?(index)
    }
}

extension ImageViewerThumbnailStripView: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        ids.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ThumbnailCell.identifier, for: indexPath)
        guard let thumbnailCell = cell as? ThumbnailCell else { return cell }
        let id = ids[indexPath.item]
        thumbnailCell.photoId = id
        let pixels = Self.thumbnailSize * traitCollection.displayScale
        loadThumbnail(id, CGSize(width: pixels, height: pixels)) { [weak thumbnailCell] image in
            guard let thumbnailCell, thumbnailCell.photoId == id else { return }
            thumbnailCell.imageView.image = image
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        notifyIfChanged(indexPath.item)
        collectionView.setContentOffset(CGPoint(x: offsetX(for: indexPath.item), y: 0), animated: true)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isUserScrolling = true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard isUserScrolling else { return }
        notifyIfChanged(nearestIndex(toOffsetX: scrollView.contentOffset.x))
    }

    /// 애매한 곳에서 놓아도 가장 가까운 사진이 상자에 오도록 멈출 위치를 바꾼다
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        targetContentOffset.pointee.x = offsetX(for: nearestIndex(toOffsetX: targetContentOffset.pointee.x))
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { finishUserScrolling() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishUserScrolling()
    }

    private func finishUserScrolling() {
        guard isUserScrolling else { return }
        notifyIfChanged(nearestIndex(toOffsetX: collectionView.contentOffset.x))
        isUserScrolling = false
    }
}

private final class ThumbnailCell: UICollectionViewCell {
    static let identifier = "ImageViewerThumbnailCell"

    /// 재사용된 셀에 늦게 온 썸네일이 그려지지 않게 비교하는 식별자
    var photoId: String?

    let imageView: UIImageView = {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        iv.layer.cornerRadius = 6
        return iv
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addSubview(imageView)
        imageView.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        photoId = nil
        imageView.image = nil
    }
}
