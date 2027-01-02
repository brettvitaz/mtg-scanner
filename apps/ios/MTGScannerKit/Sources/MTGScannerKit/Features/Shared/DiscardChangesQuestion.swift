import SwiftUI

extension View {
    /// Asks before unsaved changes are thrown away. Put it on the button that closes the sheet.
    ///
    /// A sheet with more pages needs it twice, because only its first page has that button: on the button with
    /// `isPresented.when(onFirstPage)`, and on the sheet's navigation stack for the other pages.
    func discardChangesQuestion(
        _ question: LocalizedStringKey = "Discard your changes?", button: LocalizedStringKey = "Discard Changes",
        isPresented: Binding<Bool>, discard: @escaping () -> Void
    ) -> some View {
        confirmationDialog(question, isPresented: isPresented, titleVisibility: .visible) {
            Button(button, role: .destructive, action: discard)
            Button("Keep Editing", role: .cancel) {}
        }
    }

    /// Keeps a swipe from closing a sheet with unsaved changes, and sets `isAsking` for
    /// `discardChangesQuestion` to show.
    ///
    /// SwiftUI's own `dismissalConfirmationDialog` let the swipe close the sheet on iOS 27.0.
    func asksBeforeSwipingAway(_ hasChanges: Bool, isAsking: Binding<Bool>) -> some View {
        interactiveDismissDisabled(hasChanges)
            .background(SwipeAwayObserver { isAsking.wrappedValue = true })
    }
}

extension Binding where Value == Bool {
    /// True only while `condition` holds as well.
    func when(_ condition: Bool) -> Binding<Bool> {
        Binding(get: { wrappedValue && condition }, set: { wrappedValue = $0 })
    }
}

/// Reports a swipe that `interactiveDismissDisabled` stopped, which SwiftUI has no callback for.
private struct SwipeAwayObserver: UIViewControllerRepresentable {
    let onAttempt: () -> Void

    func makeUIViewController(context: Context) -> SwipeAwayObserverController { SwipeAwayObserverController() }

    func updateUIViewController(_ controller: SwipeAwayObserverController, context: Context) {
        controller.relay.onAttempt = onAttempt
    }
}

private final class SwipeAwayObserverController: UIViewController {
    let relay = SheetDelegateRelay()

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let sheet = parent?.presentationController, sheet.delegate !== relay else { return }
        relay.original = sheet.delegate
        sheet.delegate = relay
    }
}

/// Listens for the stopped swipe and passes everything to SwiftUI's own delegate.
private final class SheetDelegateRelay: NSObject, UIAdaptivePresentationControllerDelegate {
    nonisolated(unsafe) weak var original: (any UIAdaptivePresentationControllerDelegate)?
    var onAttempt: () -> Void = {}

    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        original?.presentationControllerDidAttemptToDismiss?(presentationController)
        onAttempt()
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || original?.responds(to: selector) == true
    }

    override func forwardingTarget(for selector: Selector!) -> Any? { original }
}
