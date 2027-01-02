import Foundation

/// Which build of the app this is. scripts/write-build-info.sh writes the file during each build.
struct BuildInfo: Decodable, Equatable {
    let commit: String
    let date: Date
    let hasUncommittedChanges: Bool

    static func bundled(in bundle: Bundle = .main) -> BuildInfo? {
        guard let url = bundle.url(forResource: "BuildInfo", withExtension: "plist"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(BuildInfo.self, from: data)
    }

    static func summary(
        version: String?,
        build: BuildInfo?,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        var parts = ["Version \(version ?? "unknown")"]
        if let build {
            var style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
            style.timeZone = timeZone
            parts.append(build.date.formatted(style))
            if !build.commit.isEmpty {
                parts.append(build.commit + (build.hasUncommittedChanges ? " + uncommitted changes" : ""))
            }
        }
        return parts.joined(separator: " · ")
    }
}
