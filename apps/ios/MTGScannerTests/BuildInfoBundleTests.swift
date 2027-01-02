import XCTest
@testable import MTGScannerKit

final class BuildInfoBundleTests: XCTestCase {
    func testBuildWritesItsDateIntoTheApp() throws {
        let build = try XCTUnwrap(BuildInfo.bundled())
        XCTAssertLessThanOrEqual(build.date, Date())
    }

    func testBuildWritesItsCommitIntoTheApp() throws {
        let commit = try XCTUnwrap(BuildInfo.bundled()).commit
        XCTAssertNotNil(commit.wholeMatch(of: /[0-9a-f]{7,}/), "Unexpected commit: \(commit)")
    }
}
