import Coordinator
import SwiftUI
import UIKit

final class LoadingCoordinator: Coordinator {
    
    // MARK: - Coordinator Protocol
    
    var childCoordinators: [any Coordinator] = []
    
    var rootViewController: UIViewController {
        presentingNavigationViewController
    }
    
    // MARK: - Properties
    
    let presentingNavigationViewController: UINavigationController
    
    let viewModel: LoadingViewModel
    
    private weak var window: UIWindow?
    
    // MARK: - Private Properties
    
    private lazy var loadingViewController: UIHostingController<LoadingView> = {
        let loadingView = LoadingView(viewModel: viewModel)
        return UIHostingController(rootView: loadingView)
    }()
    
    // MARK: - Initialization
    
    init(
        viewModel: LoadingViewModel,
        presentingNavigationViewController: UINavigationController,
        window: UIWindow
    ) {
        self.viewModel = viewModel
        self.presentingNavigationViewController = presentingNavigationViewController
        self.window = window
    }
    
    // MARK: - Coordinator Lifecycle
    
    func start() {
        presentingNavigationViewController.setViewControllers(
            [loadingViewController],
            animated: false
        )
        window?.rootViewController = presentingNavigationViewController
        window?.makeKeyAndVisible()
        viewModel.setInitializing()
    }
    
    // MARK: - State Updates
    
    func showLoading(message: String? = nil) {
        presentingNavigationViewController.popToRootViewController(animated: false)
        viewModel.setLoading(message: message)
    }
    
    func showError(
        title: String? = nil,
        message: String,
        onRetry: (@Sendable () -> Void)? = nil,
        onRemove: (@Sendable () -> Void)? = nil
    ) {
        presentingNavigationViewController.popToRootViewController(animated: false)
        viewModel.setError(title: title, message: message, onRetry: onRetry, onRemove: onRemove)
    }
    
    func showLocked() {
        presentingNavigationViewController.popToRootViewController(animated: false)
        viewModel.setLocked()
    }
}

// MARK: - MigrationProgressPresenting

extension LoadingCoordinator: MigrationProgressPresenting {
    func showMigrationProgress(completedSteps: Int, totalSteps: Int) {
        presentingNavigationViewController.popToRootViewController(animated: false)
        viewModel.setMigrating(completedSteps: completedSteps, totalSteps: totalSteps)

        // The migrations block the main thread, thus the change would only be drawn after the last one. Committing the
        // transaction draws it right away.
        guard let view = loadingViewController.view else {
            return
        }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        CATransaction.flush()
    }

    func hideMigrationProgress() {
        viewModel.setLoading()
    }
}
