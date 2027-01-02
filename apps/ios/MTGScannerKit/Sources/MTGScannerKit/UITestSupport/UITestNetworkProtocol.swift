#if DEBUG
import Foundation

/// Installed before shared sessions are opened. Every HTTP request stays in-process.
public final class UITestNetworkProtocol: URLProtocol, @unchecked Sendable {
    public static func install() {
        guard URLProtocol.registerClass(UITestNetworkProtocol.self) else {
            fatalError("Unable to install UI-test network fixtures")
        }
    }

    public override static func canInit(with request: URLRequest) -> Bool {
        request.url?.scheme == "http" || request.url?.scheme == "https"
    }

    public override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    public override func startLoading() {
        // Pictures are optional, so the tests run without them.
        if let host = request.url?.host(), host.hasSuffix("scryfall.com") || host.hasSuffix("scryfall.io") {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        // A crash fails the UI workflow and retains the unexpected URL in diagnostics.
        let address = request.url?.absoluteString ?? "nil"
        fatalError("Unexpected UI-test request: \(request.httpMethod ?? "GET") \(address)")
    }

    public override func stopLoading() {}
}
#endif
