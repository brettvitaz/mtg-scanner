import UIKit
import XCTest
@testable import MTGScannerKit

/// What proof the search asks for, tried with plain colored cards and a stand-in for the card model. The real
/// model's confidences differ between chips, so they can't test these limits.
final class CardProofCropTests: XCTestCase {
    /// An upright view shows the split card whole, and one from the side is sure of a half. Close-ups show nothing.
    func testSplitCardStaysWhenOneViewShowsItWholeAndAnotherItsHalf() async throws {
        let half = CGSize(width: 200, height: 140)
        let photo = photo(of: [
            .red: CGRect(origin: CGPoint(x: 900, y: 500), size: half),
            .blue: CGRect(origin: CGPoint(x: 900, y: 640), size: half),
            .green: CGRect(x: 300, y: 500, width: 200, height: 280),
            .yellow: CGRect(x: 1500, y: 500, width: 200, height: 280)
        ])

        let crops = await crops(from: photo) { seen in
            var found = seen.boxes(of: [.green, .yellow], confidence: 0.95)
            if let red = seen.cards[.red], !seen.isCloseUp(of: seen.cards[.blue]?.union(red) ?? red) {
                if seen.isUpright(red) {
                    // The half lies on its side here, so this view is a quarter turn away.
                    found.append(CardBoundingBox(rect: red, confidence: 0.9))
                } else if let blue = seen.cards[.blue] {
                    found.append(CardBoundingBox(rect: red.union(blue), confidence: 0.7))
                }
            }
            return found
        }

        XCTAssertEqual(crops.count, 3)
        for crop in crops {
            XCTAssertEqual(crop.size.width / crop.size.height, 63.0 / 88.0, accuracy: 0.05)
        }
    }

    func testCardAsLargeAsTheOthersNeedsLessProof() async throws {
        let count = await countOfFourCards(lastCardCloseUp: 0.5)

        XCTAssertEqual(count, 4)
    }

    func testCardAsLargeAsTheOthersStillNeedsSomeProof() async throws {
        let count = await countOfFourCards(lastCardCloseUp: 0.4)

        XCTAssertEqual(count, 3)
    }

    /// Close up, the model is sure of three cards and sees the last one with `lastCardCloseUp`.
    private func countOfFourCards(lastCardCloseUp: Float) async -> Int {
        let size = CGSize(width: 200, height: 280)
        let photo = photo(of: [
            .red: CGRect(origin: CGPoint(x: 200, y: 500), size: size),
            .green: CGRect(origin: CGPoint(x: 650, y: 500), size: size),
            .blue: CGRect(origin: CGPoint(x: 1100, y: 500), size: size),
            .yellow: CGRect(origin: CGPoint(x: 1550, y: 500), size: size)
        ])
        return await crops(from: photo) { seen in
            var found = seen.boxes(of: [.red, .green, .blue], confidence: 0.95)
            // Found from two sides only, as cards seen from three need no close-up.
            if let last = seen.cards[.yellow], seen.isUpright(last) {
                found.append(CardBoundingBox(rect: last, confidence: seen.isCloseUp(of: last) ? lastCardCloseUp : 0.7))
            }
            return found
        }.count
    }

    private func photo(of cards: [PlainColor: CGRect]) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1500), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1500))
            for (color, card) in cards {
                color.uiColor.setFill()
                context.fill(card)
            }
        }
    }

    private func crops(
        from photo: UIImage, model: @escaping @Sendable (SeenCards) -> [CardBoundingBox]
    ) async -> [UIImage] {
        await CardCropService { { model(SeenCards(in: $0)) } }.detectAndCrop(image: photo).crops
    }
}

private enum PlainColor: CaseIterable {
    case red, green, blue, yellow

    var uiColor: UIColor {
        switch self {
        case .red: UIColor(red: 1, green: 0, blue: 0, alpha: 1)
        case .green: UIColor(red: 0, green: 1, blue: 0, alpha: 1)
        case .blue: UIColor(red: 0, green: 0, blue: 1, alpha: 1)
        case .yellow: UIColor(red: 1, green: 1, blue: 0, alpha: 1)
        }
    }

    init?(red: UInt8, green: UInt8, blue: UInt8) {
        switch (red > 128, green > 128, blue > 128) {
        case (true, false, false): self = .red
        case (false, true, false): self = .green
        case (false, false, true): self = .blue
        case (true, true, false): self = .yellow
        default: return nil
        }
    }
}

/// The colored cards that stand straight in a picture, normalized with a top-left origin.
private struct SeenCards {
    private(set) var cards: [PlainColor: CGRect] = [:]
    private let size: CGSize

    init(in picture: CGImage) {
        size = CGSize(width: picture.width, height: picture.height)
        let side = 256
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )?.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        var spots: [PlainColor: (box: CGRect, count: Int)] = [:]
        for index in 0..<side * side {
            let pixel = index * 4
            guard let color = PlainColor(
                red: pixels[pixel], green: pixels[pixel + 1], blue: pixels[pixel + 2]
            ) else { continue }
            let spot = CGRect(x: index % side, y: index / side, width: 1, height: 1)
            let known = spots[color] ?? (spot, 0)
            spots[color] = (known.box.union(spot), known.count + 1)
        }
        for (color, spot) in spots where CGFloat(spot.count) > spot.box.width * spot.box.height * 0.9 {
            cards[color] = spot.box.applying(CGAffineTransform(scaleX: 1 / CGFloat(side), y: 1 / CGFloat(side)))
        }
    }

    func boxes(of colors: [PlainColor], confidence: Float) -> [CardBoundingBox] {
        colors.compactMap { cards[$0] }.map { CardBoundingBox(rect: $0, confidence: confidence) }
    }

    func isUpright(_ card: CGRect) -> Bool {
        card.height * size.height > card.width * size.width
    }

    /// A close-up is at most 1.8 times as large as the card.
    func isCloseUp(of card: CGRect) -> Bool {
        max(card.width, card.height) > 0.5
    }
}
