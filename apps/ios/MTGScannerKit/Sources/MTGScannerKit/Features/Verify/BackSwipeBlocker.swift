import SwiftUI
import UIKit

extension View {
    /// Turns off going back by swiping while this page is on top. The Back button still works, and so does
    /// swiping back to this page from one it opened.
    func blocksBackSwipe() -> some View { background(BackSwipeBlocker()) }
}

/// SwiftUI has no setting for this swipe alone, so the recognizers are turned off in UIKit.
private struct BackSwipeBlocker: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> BackSwipeBlockerController { BackSwipeBlockerController() }
    func updateUIViewController(_ controller: BackSwipeBlockerController, context: Context) {}
}

final class BackSwipeBlockerController: UIViewController {
    private var blocked: [UIGestureRecognizer] = []

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Already while the page slides in. When coming back by a swipe, that swipe must be able to finish.
        if transitionCoordinator?.isInteractive != true { block() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        block()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        blocked.forEach { $0.isEnabled = true }
        blocked = []
    }

    private func block() {
        guard let navigationController else { return }
        var swipes = [navigationController.interactivePopGestureRecognizer]
        if #available(iOS 26, *) { swipes.append(navigationController.interactiveContentPopGestureRecognizer) }
        for swipe in swipes.compactMap({ $0 }) where swipe.isEnabled {
            swipe.isEnabled = false
            blocked.append(swipe)
        }
    }
}
