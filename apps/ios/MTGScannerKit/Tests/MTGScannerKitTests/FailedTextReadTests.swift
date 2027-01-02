import XCTest
@testable import MTGScannerKit

final class FailedTextReadTests: XCTestCase {
    private struct ModelNotLoaded: Error {}

    func testUnreadTextDoesNotJoinTwoCards() throws {
        let image = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }.cgImage)

        XCTAssertTrue(CropPrintedText.showsTwoCards(image) { _ in throw ModelNotLoaded() })
        XCTAssertFalse(CropPrintedText.showsTwoCards(image) { _ in [] })
    }

    func testRunLogKeepsTheFailure() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }

        OfflineRunLog(directory: directory).recordFailedRead(ModelNotLoaded(), seconds: 17.5)

        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let file = try XCTUnwrap(files.first)
        XCTAssertTrue(file.lastPathComponent.hasSuffix("-failed-read.json"))
        let entry = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(entry["error"] as? String, "ModelNotLoaded()")
        XCTAssertEqual(entry["seconds"] as? Double, 17.5)
    }
}
