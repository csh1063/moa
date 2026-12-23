//
//  BaseCoordinator.swift
//  Presentation
//
//  Created by sanghyeon on 12/18/25.
//  Copyright © 2025 sanghyeon. All rights reserved.
//

import Foundation
import UIKit
import Combine

@MainActor
open class BaseCoordinator: NSObject {

    var viewController: UIViewController?
    var hideTabBar: (() -> Void)?
    var showTabBar: (() -> Void)?
    /// 이 네비게이션 컨트롤러에서 화면이 바뀔 때마다(자식 코디네이터 포함) — 미니 진행률을 배지로 줄이는 신호
    var onNavigate: (() -> Void)?
    /// 모달로 띄운 자식이 닫힐 때 — 부모가 자식 목록에서 빼도록 presentChild가 채운다
    var onFinish: (() -> Void)?

    private var childCoordinators: [BaseCoordinator] = []

    private let alertManager: AlertManageable
    private var cancellables = Set<AnyCancellable>()

//    public override init() {}

    public init(alertManager: AlertManageable = AlertManager.shared) {
        self.alertManager = alertManager
    }

    open func start() { }

    public func start(coordinator: BaseCoordinator) {
        childCoordinators.append(coordinator)
        coordinator.start()
    }

    func remove(coordinator: BaseCoordinator) {
        childCoordinators.removeAll { $0 === coordinator }
    }

    /// 자식 코디네이터를 모달로 띄운다 — 모달은 내비게이션 뒤로가기로 닫히지 않아 didShow 정리에 안 걸려서,
    /// 닫힐 때(자식이 onFinish를 부르거나 아래로 쓸어 닫기) 목록에서 뺀다. 안 빼면 닫힌 화면이 부모가 사라질 때까지 남는다
    func presentChild(_ coordinator: BaseCoordinator, in modalNav: UINavigationController, from presenter: UIViewController?) {
        coordinator.onFinish = { [weak self, weak coordinator] in
            guard let coordinator else { return }
            self?.remove(coordinator: coordinator)
        }
        modalNav.presentationController?.delegate = coordinator
        start(coordinator: coordinator)
        presenter?.present(modalNav, animated: true)
    }

    func bindAlert(from viewModel: BaseViewModel) {
        viewModel.alertPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] item in
                self?.alertManager.enqueue(
                    title: item.title,
                    message: item.message,
                    buttons: item.buttons
                )
            }
            .store(in: &cancellables)
    }

    /// 화면이 이미 사라진 뒤처럼 ViewModel을 거칠 수 없을 때 코디네이터가 직접 알럿을 띄운다
    func showAlert(title: String?, message: String? = nil, buttons: [AlertButtonConfig]) {
        alertManager.enqueue(title: title, message: message, buttons: buttons)
    }
}

extension BaseCoordinator: UINavigationControllerDelegate {
    public func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        onNavigate?()

        guard let fromViewController = navigationController.transitionCoordinator?
            .viewController(forKey: .from) else { return }

        if navigationController.viewControllers.contains(fromViewController) { return }

        if navigationController.viewControllers.count == 1 {
            showTabBar?()
        }

        childCoordinators.forEach { coordinator in
            if coordinator.viewController === fromViewController {
                remove(coordinator: coordinator)
            }
        }
    }
}

extension BaseCoordinator: UIAdaptivePresentationControllerDelegate {
    /// 모달을 아래로 쓸어 닫았을 때 — 버튼으로 닫는 경우는 자식이 직접 onFinish를 부른다
    public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        onFinish?()
    }
}
