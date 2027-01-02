import SwiftUI
import UIKit
import ViewInspector
import XCTest
@testable import MTGScannerKit

@MainActor
final class FoilMarkTests: XCTestCase {
    func testAFoilOnlyPrintingLooksAsFoilAsAnyOther() throws {
        let foil = try foilPixels(isFoil: true, onlyFinishIsFoil: nil)
        XCTAssertGreaterThan(foil, 100)
        XCTAssertGreaterThanOrEqual(try foilPixels(isFoil: true, onlyFinishIsFoil: true), foil)
    }

    func testNonFoilIsNotFilled() throws {
        XCTAssertEqual(try foilPixels(isFoil: false, onlyFinishIsFoil: nil), 0)
        XCTAssertEqual(try foilPixels(isFoil: false, onlyFinishIsFoil: false), 0)
    }

    func testOnlyAFoilOnlyPrintingHasAGoldRing() throws {
        XCTAssertGreaterThan(try pixelCount(of: .dsFoilOnly, isFoil: true, onlyFinishIsFoil: true), 20)
        for (isFoil, onlyFinishIsFoil) in [(true, nil), (false, false), (false, nil)] as [(Bool, Bool?)] {
            let gold = try pixelCount(of: .dsFoilOnly, isFoil: isFoil, onlyFinishIsFoil: onlyFinishIsFoil)
            XCTAssertLessThanOrEqual(gold, 20, "foil: \(isFoil), only finish: \(String(describing: onlyFinishIsFoil))")
        }
    }

    func testEveryTreatmentHasASymbolAndItsOwnName() {
        for treatment in FoilTreatment.allCases {
            XCTAssertNotNil(UIImage(named: treatment.symbol, in: .mtgScannerKit, with: nil), treatment.rawValue)
            XCTAssertNotEqual(treatment.name, "Foil", treatment.rawValue)
        }
        XCTAssertEqual(Set(FoilTreatment.allCases.map(\.name)).count, FoilTreatment.allCases.count)
    }

    func testTheBarShowsTheTreatmentOfAFoilCopy() throws {
        let treatments = FoilTreatments(lists: ["surgefoil": ["a1"]])
        for (isFoil, expected) in [(true, FoilTreatment.surge), (false, nil)] as [(Bool, FoilTreatment?)] {
            let card = CollectionItem(title: "Szarekh", edition: "40K", foil: isFoil, scryfallId: "a1")
            let bar = VerifyBar(card: card, onlyFinishIsFoil: nil, treatments: treatments, onDecide: { _ in },
                                onToggleFoil: {}, onChangeCard: {}, onChoosePrinting: {})
            XCTAssertEqual(try bar.inspect().find(FoilMark.self).actualView().treatment, expected)
        }
    }

    func testAPrintingSoldFoilAndEtchedOffersEveryFinishItHas() throws {
        let treatments = FoilTreatments(lists: [FoilTreatments.etchedChoiceKey: ["a1"]])
        for (onlyFinishIsFoil, count) in [(nil, 3), (true, 2)] as [(Bool?, Int)] {
            var chosen: CardFinish?
            let card = CollectionItem(title: "Brainstorm", edition: "STA", foil: true, scryfallId: "a1")
            let bar = VerifyBar(card: card, onlyFinishIsFoil: onlyFinishIsFoil, treatments: treatments,
                                onDecide: { _ in }, onToggleFoil: {}, onSelectFinish: { chosen = $0 },
                                onChangeCard: {}, onChoosePrinting: {})
            let picker = try bar.inspect().find(ViewType.Picker.self)
            XCTAssertEqual(try picker.forEach(0).count, count)
            try picker.select(value: CardFinish.etched)
            XCTAssertEqual(chosen, .etched)
        }
    }

    func testTheMarkSwitchesOnlyAFinishThatHasAnAlternative() throws {
        for (onlyFinishIsFoil, expected) in [(nil, 1), (false, 1), (true, 0)] as [(Bool?, Int)] {
            var toggles = 0
            let card = CollectionItem(title: "Terminate", edition: "Friday Night Magic 2006", foil: true)
            let bar = VerifyBar(card: card, onlyFinishIsFoil: onlyFinishIsFoil, onDecide: { _ in },
                                onToggleFoil: { toggles += 1 }, onChangeCard: {}, onChoosePrinting: {})
            try bar.inspect().find(viewWithAccessibilityIdentifier: "verify-foil").button().tap()
            XCTAssertEqual(toggles, expected, "only finish is foil: \(String(describing: onlyFinishIsFoil))")
        }
    }

    /// Counts the pixels in the foil fill color on the verify page's bar in dark mode.
    private func foilPixels(isFoil: Bool, onlyFinishIsFoil: Bool?) throws -> Int {
        try pixelCount(of: .dsFoil, isFoil: isFoil, onlyFinishIsFoil: onlyFinishIsFoil)
    }

    private func pixelCount(of color: Color, isFoil: Bool, onlyFinishIsFoil: Bool?) throws -> Int {
        let card = CollectionItem(title: "Terminate", edition: "Friday Night Magic 2006", foil: isFoil)
        let bar = VerifyBar(card: card, onlyFinishIsFoil: onlyFinishIsFoil, onDecide: { _ in },
                            onToggleFoil: {}, onChangeCard: {}, onChoosePrinting: {})
        let renderer = ImageRenderer(
            content: bar.frame(width: 366).background(Color.dsBackground).environment(\.colorScheme, .dark)
        )
        let image = try XCTUnwrap(renderer.cgImage)
        let fill = try self.color(of: color)
        return try pixels(of: image).filter { pixel in
            zip(pixel, fill).allSatisfy { abs(Int($0) - Int($1)) <= 6 }
        }.count
    }

    private func color(of color: Color) throws -> [UInt8] {
        let swatch = ImageRenderer(content: color.frame(width: 2, height: 2).environment(\.colorScheme, .dark))
        return try XCTUnwrap(try pixels(of: XCTUnwrap(swatch.cgImage)).first)
    }

    private func pixels(of image: CGImage) throws -> [[UInt8]] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &data, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        try XCTUnwrap(context).draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return stride(from: 0, to: data.count, by: 4).map { Array(data[$0..<$0 + 3]) }
    }
}
