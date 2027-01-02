import SwiftData
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class ResultScanEvidenceTests: XCTestCase {
    func testEachCardReopensWithItsOwnPicture() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "results.store")
        let pictures = [try jpeg(.red), try jpeg(.blue)]
        do {
            let container = try store(url)
            let queue = RecognitionQueue(recognize: { data, _ in
                OfflineScan(card: RecognizedCard(title: data == pictures[0].uploadData ? "First" : "Second"))
            })
            for picture in pictures {
                queue.enqueue(payload: picture, isCropped: true, modelContext: container.mainContext)
            }
            for _ in 0..<200 where queue.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(queue.completedCount, 2)
            try container.mainContext.save()
        }
        let container = try store(url)
        let items = try container.mainContext.fetch(FetchDescriptor<CollectionItem>())
        XCTAssertEqual(Set(items.map(\.title)), ["First", "Second"])
        for item in items {
            let expected = item.title == "First" ? pictures[0] : pictures[1]
            XCTAssertEqual(item.resultScanJPEG, expected.uploadData)
            XCTAssertNotNil(item.resultScanImage)
        }
    }

    func testAPictureThatIsNotAJPEGIsSavedAsOne() throws {
        let picture = image(.red)
        let item = CollectionItem(title: "Island", edition: "Test")
        item.attachResultEvidence(payload: RecognitionImagePayload(
            displayImage: picture, uploadData: try XCTUnwrap(picture.pngData()), contentType: "image/png"))
        XCTAssertEqual(item.resultScanJPEG, ResultScanEvidence.prepare(image: picture))
        XCTAssertNotNil(item.resultScanImage)
    }

    func testPreparationPreservesBoundsNormalizesOrientationAndNeverUpscales() throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1400)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 1400))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 1300, width: 800, height: 100))
        }
        let cgImage = try XCTUnwrap(source.cgImage)
        let rotated = UIImage(cgImage: cgImage, scale: 1, orientation: .right)
        let jpeg = try XCTUnwrap(ResultScanEvidence.prepare(image: rotated))
        let prepared = try XCTUnwrap(UIImage(data: jpeg))
        XCTAssertEqual(prepared.imageOrientation, .up)
        XCTAssertEqual(prepared.size.width, 1000, accuracy: 1)
        XCTAssertEqual(prepared.size.height, 571, accuracy: 1)
        let pixels = try XCTUnwrap(prepared.cgImage)
        let strip = try XCTUnwrap(pixels.cropping(to: CGRect(x: 0, y: 0, width: 30, height: 500)))
        let data = try XCTUnwrap(strip.dataProvider?.data)
        let bytes = try XCTUnwrap(CFDataGetBytePtr(data))
        XCTAssertGreaterThan(bytes[2], bytes[0], "Bottom card boundary must remain blue after rotation")
        let small = try XCTUnwrap(ResultScanEvidence.prepare(image: image(.green)))
        XCTAssertEqual(UIImage(data: small)?.size, CGSize(width: 100, height: 140))
        XCTAssertNil(ResultScanEvidence.prepare(image: UIImage()))
    }

    func testRealCropsRetainCollectorAreaForVisualReview() throws {
        let names = ["table-good-teferis-protection", "auto-good-kruphix-god-of-horizons",
                     "auto-good-cauldrons-of-souls"]
        let directory = FileManager.default.temporaryDirectory.appending(path: "result-evidence-visual-review")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in names {
            let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "jpg"))
            let image = try XCTUnwrap(UIImage(data: Data(contentsOf: url)))
            let jpeg = try XCTUnwrap(ResultScanEvidence.prepare(image: image))
            let prepared = try XCTUnwrap(UIImage(data: jpeg))
            XCTAssertLessThanOrEqual(max(prepared.size.width, prepared.size.height), 1000)
            XCTAssertEqual(prepared.size.width / prepared.size.height, image.size.width / image.size.height,
                           accuracy: 0.002)
            try jpeg.write(to: directory.appending(path: name + ".jpg"))
        }
        print("Result evidence validation JPEGs: \(directory.path)")
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func store(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: CollectionItem.self, CardCollection.self, Deck.self,
                           configurations: ModelConfiguration(url: url))
    }

    private func jpeg(_ color: UIColor) throws -> RecognitionImagePayload {
        try XCTUnwrap(RecognitionImagePayload.generatedJPEG(from: image(color)))
    }

    private func image(_ color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 100, height: 140), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 140))
        }
    }
}
