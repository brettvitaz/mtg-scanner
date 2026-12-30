import CoreML
import UIKit
import XCTest
@testable import MTGScannerKit

/// Runs the app's real card model on whole photos. Package tests have no bundled model.
/// Subclasses split the slow photos so that they can run at the same time.
class MultiCardCropTestCase: XCTestCase {
    private static let model = Task { try await MLModel.compileModel(at: modelPackage) }

    private static var repository: URL {
        // <repository>/apps/ios/MTGScannerKit/Tests/MTGScannerKitTests/<this file>
        (0..<6).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    }

    private static var modelPackage: URL {
        repository.appendingPathComponent("apps/ios/MTGScanner/Support/MTGCardDetector.mlpackage")
    }

    func makeService() async throws -> CardCropService {
        let modelURL = try await Self.model.value
        let detector = try XCTUnwrap(YOLOCardDetector(modelURL: modelURL))
        return CardCropService(detectCards: CardCropService.cardBoxDetector(detector))
    }

    func crops(in sample: String) async throws -> [UIImage] {
        let service = try await makeService()
        return await service.detectAndCrop(image: try loadSample(sample)).crops
    }

    func loadSample(_ name: String) throws -> UIImage {
        let url = Self.repository.appendingPathComponent("samples/test").appendingPathComponent(name)
        return try XCTUnwrap(UIImage(contentsOfFile: url.path), "Could not load \(url.path)")
    }

    func assertCardShaped(_ crops: [UIImage], file: StaticString = #filePath, line: UInt = #line) throws {
        for crop in crops {
            XCTAssertEqual(crop.size.width / crop.size.height, 63.0 / 88.0, accuracy: 0.02, file: file, line: line)
        }
    }

    /// The first crops must show these names in their top fifth.
    func assertNames(
        _ names: [String], in crops: [UIImage], file: StaticString = #filePath, line: UInt = #line
    ) throws {
        for (name, crop) in zip(names, crops) {
            let image = try XCTUnwrap(crop.cgImage)
            let title = CGRect(x: 0, y: 0, width: image.width, height: image.height / 5)
            let text = try readText(in: try XCTUnwrap(image.cropping(to: title)))
            XCTAssertTrue(text.contains(name), "\(name) not in \(text)", file: file, line: line)
        }
    }

    func readText(in image: CGImage) throws -> String {
        try CropOrientation.readLines(in: image).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }
}
