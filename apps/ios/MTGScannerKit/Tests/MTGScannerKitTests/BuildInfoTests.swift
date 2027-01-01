import XCTest
@testable import MTGScannerKit

final class BuildInfoTests: XCTestCase {
    func testSummaryShowsVersionDateAndCommit() throws {
        XCTAssertEqual(try summary(changes: false), "Version 0.1.0 · Jan 1, 2027 at 2:24 PM · bd76737")
    }

    func testSummaryMarksUncommittedChanges() throws {
        XCTAssertEqual(
            try summary(changes: true),
            "Version 0.1.0 · Jan 1, 2027 at 2:24 PM · bd76737 + uncommitted changes"
        )
    }

    func testSummaryLeavesOutMissingCommit() throws {
        XCTAssertEqual(try summary(commit: "", changes: false), "Version 0.1.0 · Jan 1, 2027 at 2:24 PM")
    }

    func testSummaryWithoutBuildInfoShowsOnlyVersion() {
        XCTAssertEqual(BuildInfo.summary(version: "0.1.0", build: nil), "Version 0.1.0")
    }

    private func summary(commit: String = "bd76737", changes: Bool) throws -> String {
        let text = BuildInfo.summary(
            version: "0.1.0",
            build: BuildInfo(
                commit: commit,
                date: Date(timeIntervalSince1970: 1_798_842_240),
                hasUncommittedChanges: changes
            ),
            locale: Locale(identifier: "en_US"),
            timeZone: try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        )
        // The system puts a narrow no-break space before AM and PM.
        return text.replacingOccurrences(of: "\u{202F}", with: " ")
    }
}
