#if DEBUG
import SwiftUI

/// Shows one preview route after another without relaunching the app, so that UI tests pay for one launch.
///
/// A test writes a request to the file named by `-UI_TEST_ROUTE_REQUEST`. Every request builds its route from
/// scratch in a window of its own, and its id is written next to the request once the route is on screen.
public struct SwitchingPreviewView: View {
    private let file: URL
    @Environment(\.scenePhase) private var scenePhase
    @State private var switcher = PreviewSwitcher()

    public init(file: URL) {
        self.file = file
    }

    public var body: some View {
        Color.clear
            .onChange(of: scenePhase, initial: true) { switcher.scenePhase = scenePhase }
            .task { @MainActor in
                while !Task.isCancelled {
                    await switcher.showNewRequest(in: file)
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
    }
}

/// A window made outside SwiftUI's scenes is never told that the app became active or went to the background.
/// As a modifier it passes that on without building the route again.
private struct ScenePhaseForwarding: ViewModifier {
    let switcher: PreviewSwitcher

    func body(content: Content) -> some View {
        content.environment(\.scenePhase, switcher.scenePhase)
    }
}

@MainActor
@Observable
private final class PreviewSwitcher {
    private struct Request: Decodable {
        let id: String
        let route: String
        let defaults: [String: String]
    }

    var scenePhase = ScenePhase.inactive
    private var shownID: String?
    private var window: UIWindow?

    func showNewRequest(in file: URL) async {
        guard scenePhase == .active, let data = try? Data(contentsOf: file),
              let request = try? JSONDecoder().decode(Request.self, from: data), request.id != shownID,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        shownID = request.id
        await closeWindow()
        // The same place launch arguments go, so a route sees the settings a launch would have given it.
        UserDefaults.standard.setVolatileDomain(request.defaults, forName: UserDefaults.argumentDomain)
        // A window keeps its own focus and presented sheets, so nothing carries over from the last route.
        let next = UIWindow(windowScene: scene)
        next.rootViewController = UIHostingController(
            rootView: PreviewGalleryRootView(route: request.route).modifier(ScenePhaseForwarding(switcher: self))
        )
        next.makeKeyAndVisible()
        window = next
        next.layoutIfNeeded()
        CATransaction.flush()
        try? Data(request.id.utf8).write(to: file.appendingPathExtension("shown"), options: .atomic)
    }

    private func closeWindow() async {
        guard let old = window else { return }
        UIView.performWithoutAnimation {
            old.endEditing(true)
            old.rootViewController?.dismiss(animated: false)
        }
        old.isHidden = true
        old.rootViewController = nil
        window = nil
        try? await Task.sleep(for: .milliseconds(50))
    }
}
#endif
