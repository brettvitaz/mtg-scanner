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

    /// The nine cards of `binder_page_1.jpg`. Several tests build photos from them, and each search takes seconds,
    /// so they share one.
    private static let sharedBinderCards = Task { try await crops(in: loadSample("binder_page_1.jpg")) }

    func binderCards() async throws -> [UIImage] {
        let cards = try await Self.sharedBinderCards.value
        return try XCTUnwrap(cards.count == 9 ? cards : nil)
    }

    func makeService() async throws -> CardCropService {
        try await Self.makeService()
    }

    private static func makeService() async throws -> CardCropService {
        if let model = try MacCardModel.ifRunning() {
            let detectCards: CardBoxDetector = { model.detect(in: $0) }
            return CardCropService { detectCards }
        }
        return try await makeSimulatorService()
    }

    /// `moved` changes the boxes of the simulator's card model.
    static func makeSimulatorService(moved: @escaping @Sendable (CGRect) -> CGRect) async throws -> CardCropService {
        let detectCards = try await simulatorDetector()
        let detectMoved: CardBoxDetector = { image in
            detectCards(image).map { CardBoundingBox(rect: moved($0.rect), confidence: $0.confidence) }
        }
        return CardCropService { detectMoved }
    }

    /// Always runs the card model in the simulator.
    static func makeSimulatorService() async throws -> CardCropService {
        let detectCards = try await simulatorDetector()
        return CardCropService { detectCards }
    }

    static func simulatorDetector() async throws -> CardBoxDetector {
        let modelURL = try await model.value
        return CardCropService.cardBoxDetector(try XCTUnwrap(YOLOCardDetector(modelURL: modelURL)))
    }

    func crops(in sample: String) async throws -> [UIImage] {
        try await Self.crops(in: Self.loadSample(sample))
    }

    static func crops(in photo: UIImage) async throws -> [UIImage] {
        try await makeService().detectAndCrop(image: photo).crops
    }

    func loadSample(_ name: String) throws -> UIImage {
        try Self.loadSample(name)
    }

    private static func loadSample(_ name: String) throws -> UIImage {
        let url = repository.appendingPathComponent("samples/test").appendingPathComponent(name)
        return try XCTUnwrap(UIImage(contentsOfFile: url.path), "Could not load \(url.path)")
    }

    struct PlacedCard {
        let image: UIImage
        let center: CGPoint
        var degrees: CGFloat = 0
        var scale: CGFloat = 1
    }

    let table = CGSize(width: 2400, height: 1800)

    func turned(_ image: UIImage, _ degrees: CGFloat) throws -> UIImage {
        UIImage(cgImage: try XCTUnwrap(TurnedPhoto(try XCTUnwrap(image.cgImage), degrees: degrees)).image)
    }

    /// Cards on a plain table.
    func drawnTable(_ cards: [PlacedCard], cardWidth: CGFloat, size: CGSize) -> UIImage {
        let card = CGSize(width: cardWidth, height: cardWidth * 88 / 63)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.59, green: 0.55, blue: 0.51, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for placed in cards {
                context.cgContext.saveGState()
                context.cgContext.translateBy(x: placed.center.x, y: placed.center.y)
                context.cgContext.rotate(by: placed.degrees * .pi / 180)
                context.cgContext.scaleBy(x: placed.scale, y: placed.scale)
                placed.image.draw(in: CGRect(
                    x: -card.width / 2, y: -card.height / 2, width: card.width, height: card.height
                ))
                context.cgContext.restoreGState()
            }
        }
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
            // Reads the whole card, because iOS 26.5 can miss the name when it only gets the top strip. Vision
            // counts from the bottom.
            let lines = try CropOrientation.readLines(in: try XCTUnwrap(crop.cgImage))
            let text = lines.filter { $0.boundingBox.minY > 0.8 }
                .compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
            XCTAssertTrue(text.contains(name), "\(name) not in \(text)", file: file, line: line)
        }
    }

    func readText(in image: CGImage) throws -> String {
        try CropOrientation.readLines(in: image).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }
}
