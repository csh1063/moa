//
//  BurstViewerTransition.swift
//  Presentation
//
//  Created by sanghyeon on 12/15/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit

/// 뷰어 → 연사 뷰어 전환 — 새 화면이 올라오는 대신, 보던 사진이 위쪽 영역 크기로 줄어들고 아래 띠가 올라온다. 닫을 땐 반대로
final class BurstViewerTransition: NSObject, UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning {

    private var isPresenting = true

    func animationController(forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        isPresenting = true
        return self
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        isPresenting = false
        return self
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        0.35
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        guard let fromVC = transitionContext.viewController(forKey: .from) as? ImageViewerViewController,
              let toVC = transitionContext.viewController(forKey: .to) as? ImageViewerViewController else {
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            return
        }
        if isPresenting {
            present(viewer: fromVC, burst: toVC, context: transitionContext)
        } else {
            dismiss(burst: fromVC, viewer: toVC, context: transitionContext)
        }
    }

    // MARK: - Present

    private func present(viewer: ImageViewerViewController, burst: ImageViewerViewController, context: UIViewControllerContextTransitioning) {
        let container = context.containerView
        let burstView = burst.view!
        burstView.frame = context.finalFrame(for: burst)
        container.addSubview(burstView)
        burstView.layoutIfNeeded()

        let source = viewer.transitionImageView
        let snapshot = source.flatMap { makeSnapshot(of: $0, in: container) }
        let target = snapshot.flatMap { $0.image }.map { burst.transitionImageFrame(for: $0.size, in: container) }

        source?.isHidden = true
        burst.setImageAreaHidden(snapshot != nil)
        burst.setThumbnailStripOffscreen(true)
        burstView.alpha = 0
        if let snapshot { container.addSubview(snapshot) }

        animate(context: context) {
            burstView.alpha = 1
            burst.setThumbnailStripOffscreen(false)
            if let snapshot, let target { snapshot.frame = target }
        } completion: {
            burst.setImageAreaHidden(false)
            source?.isHidden = false
            snapshot?.removeFromSuperview()
        }
    }

    // MARK: - Dismiss

    private func dismiss(burst: ImageViewerViewController, viewer: ImageViewerViewController, context: UIViewControllerContextTransitioning) {
        let container = context.containerView
        let burstView = burst.view!

        let source = burst.transitionImageView
        let snapshot = source.flatMap { makeSnapshot(of: $0, in: container) }
        let target = snapshot.flatMap { $0.image }.map { viewer.transitionImageFrame(for: $0.size, in: container) }
        let destination = viewer.transitionImageView

        burst.setImageAreaHidden(snapshot != nil)
        destination?.isHidden = snapshot != nil
        if let snapshot { container.addSubview(snapshot) }

        animate(context: context) {
            burstView.alpha = 0
            burst.setThumbnailStripOffscreen(true)
            if let snapshot, let target { snapshot.frame = target }
        } completion: {
            destination?.isHidden = false
            snapshot?.removeFromSuperview()
            if context.transitionWasCancelled {
                burstView.alpha = 1
                burst.setImageAreaHidden(false)
                burst.setThumbnailStripOffscreen(false)
            } else {
                burstView.removeFromSuperview()
            }
        }
    }

    // MARK: - Helpers

    private func makeSnapshot(of imageView: UIImageView, in container: UIView) -> UIImageView? {
        guard let image = imageView.image else { return nil }
        let snapshot = UIImageView(image: image)
        snapshot.contentMode = .scaleAspectFill
        snapshot.clipsToBounds = true
        snapshot.frame = imageView.convert(imageView.bounds, to: container)
        return snapshot
    }

    private func animate(context: UIViewControllerContextTransitioning, animations: @escaping () -> Void, completion: @escaping () -> Void) {
        UIView.animate(withDuration: transitionDuration(using: context), delay: 0,
                       usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                       options: [.curveEaseInOut], animations: animations) { _ in
            completion()
            context.completeTransition(!context.transitionWasCancelled)
        }
    }
}
