//
//  ImageViewerCell.swift
//  Presentation
//
//  Created by sanghyeon on 5/7/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import SnapKit
import PhotosUI

final class ImageViewerCell: UICollectionViewCell, UIScrollViewDelegate {

    static let identifier = "ImageViewerCell"

    // MARK: - UI

    private let scrollView: UIScrollView = {
        let sv = UIScrollView()
        sv.minimumZoomScale = 1.0
        sv.maximumZoomScale = 5.0
        sv.showsHorizontalScrollIndicator = false
        sv.showsVerticalScrollIndicator = false
        sv.bouncesZoom = true
        sv.contentInsetAdjustmentBehavior = .never
        return sv
    }()

    let imageView: UIImageView = {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFit
        iv.clipsToBounds = true
        return iv
    }()

    /// 이미지가 아직 없을 때(iCloud에서 내려받는 중 등) 빈 화면 대신 보여준다
    private let loadingIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.color = .white
        indicator.hidesWhenStopped = true
        return indicator
    }()

    /// 라이브 포토일 때만 imageView 위에 얹는다 — imageView가 확대 대상이라 같이 확대된다
    private var livePhotoView: PHLivePhotoView?
    var hasLivePhoto: Bool { livePhotoView?.livePhoto != nil }

    // MARK: - Init

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 스크롤뷰 크기(오토레이아웃)는 contentView 레이아웃 때 정해진다 — 먼저 확정해야 이미지 자리를 계산할 수 있다
        // (안 하면 이미지가 바로 들어온 새 셀은 크기 0으로 계산된 채 남아 안 보인다)
        contentView.layoutIfNeeded()
        updateImageFrame()
    }

    /// 재사용된 셀에 늦게 온 이미지가 그려지지 않게 비교하는 식별자
    var currentPhotoId: String?
    /// 화면 밖으로 나가 재사용되면 아직 안 끝난 원본 불러오기를 취소한다
    var imageLoadTask: Task<Void, Never>?

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.image = nil
        scrollView.zoomScale = 1.0
        currentPhotoId = nil
        imageLoadTask?.cancel()
        imageLoadTask = nil
        livePhotoView?.stopPlayback()
        livePhotoView?.removeFromSuperview()
        livePhotoView = nil
        imageView.isUserInteractionEnabled = false
        loadingIndicator.startAnimating()
    }

    // MARK: - Configure

    private func setupViews() {

        scrollView.delegate = self
        contentView.addSubview(scrollView)
        scrollView.addSubview(imageView)
        scrollView.snp.makeConstraints { $0.edges.equalToSuperview() }
        contentView.addSubview(loadingIndicator)
        loadingIndicator.snp.makeConstraints { $0.center.equalToSuperview() }
        loadingIndicator.startAnimating()

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
    }

    func configure(image: UIImage?) {
        imageView.image = image
        if image == nil { loadingIndicator.startAnimating() } else { loadingIndicator.stopAnimating() }
        scrollView.zoomScale = 1.0
        updateImageFrame()
    }

    func setLivePhoto(_ livePhoto: PHLivePhoto?) {
        guard let livePhoto else { return }
        if livePhotoView == nil {
            let view = PHLivePhotoView(frame: imageView.bounds)
            view.contentMode = .scaleAspectFit
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            imageView.addSubview(view)
            // 꺼져 있으면 하위 뷰인 PHLivePhotoView의 길게 누르기 제스처가 터치를 못 받는다
            imageView.isUserInteractionEnabled = true
            livePhotoView = view
        }
        livePhotoView?.livePhoto = livePhoto
    }

    private func updateImageFrame() {
        guard let image = imageView.image else {
            imageView.frame = scrollView.bounds
            return
        }
        let size = aspectFitSize(for: image.size, in: scrollView.bounds.size)
        imageView.frame = CGRect(
            x: max(0, (scrollView.bounds.width - size.width) / 2),
            y: max(0, (scrollView.bounds.height - size.height) / 2),
            width: size.width,
            height: size.height
        )
        scrollView.contentSize = size
    }

    private func aspectFitSize(for imageSize: CGSize, in containerSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return containerSize }
        let widthRatio = containerSize.width / imageSize.width
        let heightRatio = containerSize.height / imageSize.height
        let scale = min(widthRatio, heightRatio)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    // MARK: - Double Tap Zoom

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if scrollView.zoomScale > 1.0 {
            scrollView.setZoomScale(1.0, animated: true)
        } else {
            let point = gesture.location(in: imageView)
            let rect = CGRect(x: point.x - 50, y: point.y - 50, width: 100, height: 100)
            scrollView.zoom(to: rect, animated: true)
        }
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let offsetX = max((scrollView.bounds.width - scrollView.contentSize.width) / 2, 0)
        let offsetY = max((scrollView.bounds.height - scrollView.contentSize.height) / 2, 0)
        imageView.frame.origin = CGPoint(x: offsetX, y: offsetY)
    }
}
