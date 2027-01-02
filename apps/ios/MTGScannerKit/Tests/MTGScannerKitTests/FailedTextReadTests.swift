import XCTest
@testable import MTGScannerKit

final class FailedTextReadTests: XCTestCase {
    private struct ModelNotLoaded: Error {}

    func testFailedReadGetsASecondTry() throws {
        var reads = 0, failedTries: [Int] = []
        let text = try CropOrientation.tryingTwice({
            reads += 1
            if reads == 1 { throw ModelNotLoaded() }
            return "Wear"
        }, onFailure: { _, attempt, _ in failedTries.append(attempt) })

        XCTAssertEqual(text, "Wear")
        XCTAssertEqual(failedTries, [1])
    }

    func testSecondFailureIsReportedAndThrown() {
        var failedTries: [Int] = []
        XCTAssertThrowsError(try CropOrientation.tryingTwice(
            { throw ModelNotLoaded() }, onFailure: { _, attempt, _ in failedTries.append(attempt) }
        ))
        XCTAssertEqual(failedTries, [1, 2])
    }

    func testCardWithoutTextIsNoFailure() throws {
        var reads = 0
        let lines = try CropOrientation.tryingTwice({ () -> [String] in
            reads += 1
            return []
        }, onFailure: { _, _, _ in XCTFail("Nothing failed") })

        XCTAssertEqual(lines, [])
        XCTAssertEqual(reads, 1)
    }

    func testRunLogKeepsTheFailure() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }

        OfflineRunLog(directory: directory).recordFailedRead(ModelNotLoaded(), attempt: 2, seconds: 17.5)

        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let file = try XCTUnwrap(files.first)
        XCTAssertTrue(file.lastPathComponent.hasSuffix("-failed-read.json"))
        let entry = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(entry["error"] as? String, "ModelNotLoaded()")
        XCTAssertEqual(entry["attempt"] as? Int, 2)
        XCTAssertEqual(entry["seconds"] as? Double, 17.5)
    }
}
