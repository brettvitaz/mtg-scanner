import SwiftUI
import WebKit

/// Card Kingdom's site inside the app, for lists too long to open in the default browser.
struct CardKingdomBuilderScreen: View {
    @State private var state = CardKingdomPageState()
    let lines: [String]

    var body: some View {
        Group {
            if let request = CardKingdomBuilderRequest.post(lines: lines) {
                CardKingdomWebView(request: request, state: state)
            }
        }
        .overlay {
            if !state.hasLoaded, let message = state.errorMessage {
                ContentUnavailableView(
                    "Card Kingdom didn’t open", systemImage: "wifi.exclamationmark",
                    description: Text("\(message)\n\nGo back to try again or copy the list.")
                )
                .background(Color.dsBackground)
            } else if state.isLoading {
                ProgressView()
            }
        }
        .alert("Page didn’t load", isPresented: $state.showsLoadAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(state.errorMessage ?? "")
        }
        .navigationTitle("Card Kingdom")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

@MainActor
@Observable
final class CardKingdomPageState {
    private(set) var isLoading = true
    private(set) var errorMessage: String?
    /// Once a page has loaded, a later failure leaves it usable, so it only gets an alert.
    private(set) var hasLoaded = false
    var showsLoadAlert = false

    func started() {
        isLoading = true
        errorMessage = nil
    }

    func finished() {
        isLoading = false
        hasLoaded = true
    }

    func failed(_ error: Error) {
        isLoading = false
        // A newer navigation replacing this one is not a failure.
        guard (error as? URLError)?.code != .cancelled else { return }
        errorMessage = error.localizedDescription
        showsLoadAlert = hasLoaded
    }
}

private struct CardKingdomWebView: UIViewRepresentable {
    let request: URLRequest
    let state: CardKingdomPageState

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }

    func makeUIView(context: Context) -> WKWebView {
        // The default configuration keeps cookies, so a Card Kingdom sign-in lasts between visits.
        let webView = WKWebView()
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(request)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let state: CardKingdomPageState

        init(state: CardKingdomPageState) { self.state = state }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
            state.started()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
            state.finished()
        }

        func webView(
            _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error
        ) {
            state.failed(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
            state.failed(error)
        }

        /// Opens links meant for a new tab in the same page, which has no tabs.
        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            webView.load(navigationAction.request)
            return nil
        }
    }
}
