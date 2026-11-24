//
//  ImageLoadable.swift
//  Presentation
//
//  Created by sanghyeon on 3/16/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import Domain

/// 셀은 configure 때 이 로더를 받아 이미지를 불러온다 — 화면 뷰모델(메인)과 셀(메인)에서만 쓴다
@MainActor
protocol ImageLoadable {
    func loadImage(id: String, size: CGSize) async -> UIImage?
    /// 썸네일용 — 저화질 → 고화질 순으로 메인 스레드에서 콜백. 기본 구현은 loadImage 결과를 고화질로 한 번만
    func loadImageProgressive(id: String, size: CGSize, onImage: @escaping (UIImage?, _ isFinal: Bool) -> Void)
}

extension ImageLoadable {
    func loadImageProgressive(id: String, size: CGSize, onImage: @escaping (UIImage?, Bool) -> Void) {
        Task {
            let image = await loadImage(id: id, size: size)
            onImage(image, true)
        }
    }

    /// 얼굴/동물 커버 크롭 — 크롭 후 해상도가 낮아지지 않게 원본은 넉넉한 고정 크기로 불러온다. 위치가 없으면 원본 그대로
    func loadCroppedImage(id: String, boundingBox: CGRect?, scale: CGFloat) async -> UIImage? {
        guard !id.isEmpty,
              let image = await loadImage(id: id, size: CGSize(width: 1024, height: 1024)) else { return nil }
        guard let boundingBox, let cgImage = image.cgImage,
              let cropped = Self.crop(cgImage, to: boundingBox, scale: scale) else { return image }
        return UIImage(cgImage: cropped)
    }

    /// boundingBox는 Vision 정규화 좌표(원점 좌하단, 0~1) 기준
    private static func crop(_ image: CGImage, to boundingBox: CGRect, scale: CGFloat) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)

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
}

/// 뷰모델 없이 유스케이스만 가진 화면(시트, 미리보기)용 로더
struct PhotoImageLoader: ImageLoadable {
    let imageUseCase: PhotoImageUseCase

    func loadImage(id: String, size: CGSize) async -> UIImage? {
        guard let cgImage: CGImage = try? await imageUseCase.loadImage(id: id, type: .specialSize(size)).cgImage else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
