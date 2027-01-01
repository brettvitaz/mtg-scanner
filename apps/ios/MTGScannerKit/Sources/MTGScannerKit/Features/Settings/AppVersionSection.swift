import SwiftUI

struct AppVersionSection: View {
    private let summary = BuildInfo.summary(
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        build: BuildInfo.bundled()
    )

    var body: some View {
        Section {
        } footer: {
            Text(summary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .accessibilityIdentifier("app-version")
        }
    }
}
