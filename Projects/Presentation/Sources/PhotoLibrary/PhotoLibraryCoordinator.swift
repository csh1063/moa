//
//  PhotoLibraryCoordinator.swift
//  Presentation
//
//  Created by sanghyeon on 12/22/25.
//  Copyright © 2025 sanghyeon. All rights reserved.
//

import Foundation
import UIKit
import Combine
import Domain

@MainActor
final class PhotoLibraryCoordinator: BaseCoordinator {

    private let diContainer: PhotoLibraryDIContainer
    private let tabbarViewModel: TabbarViewModel

    private let navigationController = UINavigationController()

    init(diContainer: PhotoLibraryDIContainer, tabbarViewModel: TabbarViewModel) {
        self.diContainer = diContainer
        self.tabbarViewModel = tabbarViewModel

        super.init()
    }

    override func start() {
        let viewModel = diContainer.makePhotoLibraryViewModel(tabbarViewModel: tabbarViewModel)
        viewModel.onAction = { [weak self, weak viewModel] action in
            switch action {
            case .selectPhoto(let photoDetails, let index):
                self?.showDetail(photoDetails, index: index, deletingWith: viewModel)
            }
        }
        bindAlert(from: viewModel)
        let vc = PhotoLibraryViewController(viewModel: viewModel)

        navigationController.viewControllers = [vc]
        self.viewController = vc
    }

    func startAndReturn() -> UINavigationController {
        start(coordinator: self)
//        navigationController.tabBarItem =
//            UITabBarItem(title: "Tab1", image: nil, selectedImage: nil)
        return navigationController
    }

    func showDetail(_ photoDetails: [PhotoDetail], index: Int, deletingWith owner: PhotoLibraryViewModel?) {
        let vm = diContainer.makeImageViewerViewModel(photoDetails: photoDetails, index: index, canDelete: owner != nil)
        vm.onAction = { [weak self, weak owner, weak vm] action in
            switch action {
            case .pageChanged(let id):
                (self?.viewController as? PhotoLibraryViewController)?.scrollToItem(id: id)
            case .selectionChanged: break
            case .deleteRequested(let id):
                owner?.send(.deleteFromViewer(id: id) { vm?.send(.photoDeleted(id: id)) })
            }
        }
        let vc = ImageViewerViewController(viewModel: vm)

        navigationController.present(vc, animated: true)
    }
}
