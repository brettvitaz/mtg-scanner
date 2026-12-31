import SwiftData
import XCTest
@testable import MTGScannerKit

@MainActor
final class PrintingConfidenceTests: XCTestCase {
    private typealias Fixture = CardListOperationTestFixtures

    func testAMeasuredConfidenceIsShownWithWhatToCheck() {
        XCTAssertEqual(item(confidence: 0.6).uncertainty, "Printing uncertain, about 60% likely")
        XCTAssertEqual(item(confidence: 0.15, name: true).uncertainty, "Card uncertain, about 15% likely")
        XCTAssertEqual(item(confidence: 0.05, name: true).uncertainty, "Card uncertain, under 10% likely")
    }

    func testTheVerifyPageShowsOnlyTheNumber() {
        XCTAssertEqual(item(confidence: 0.6).shortConfidence, "~60%")
        XCTAssertEqual(item(confidence: 0.05).shortConfidence, "<10%")
        XCTAssertNil(item(confidence: nil).shortConfidence)
        let sure = item(confidence: 0.6)
        sure.isPrintingUncertain = false
        XCTAssertNil(sure.shortConfidence)
    }

    func testCardsWithoutAMeasuredConfidenceShowWordsOnly() {
        XCTAssertEqual(item(confidence: nil).uncertainty, "Printing uncertain")
        let sure = item(confidence: 0.6)
        sure.isPrintingUncertain = false
        XCTAssertNil(sure.uncertainty)
    }

    func testTheConfidenceStaysWithTheCard() {
        let saved = item(confidence: 0.6)
        XCTAssertEqual(saved.duplicate().printingConfidence, 0.6)
        XCTAssertEqual(CollectionItem(from: saved.toRecognizedCard()).printingConfidence, 0.6)
        XCTAssertEqual(CardItemSnapshot(saved).makeItem().printingConfidence, 0.6)
    }

    func testAMergedRowTakesEverythingFromTheSureCopy() throws {
        let context = try Fixture.context()
        let row = item(confidence: 0.15, name: true)
        context.insert(row)
        let sure = Fixture.item(1)
        row.addCopies(1, of: sure)
        XCTAssertFalse(row.isPrintingUncertain)
        XCTAssertFalse(row.isNameUncertain)
        XCTAssertNil(row.printingConfidence)

        var snapshot = CardItemSnapshot(item(confidence: 0.15, name: true))
        snapshot.confirm(ifSureIn: CardItemSnapshot(sure))
        let merged = snapshot.makeItem()
        XCTAssertFalse(merged.isPrintingUncertain)
        XCTAssertFalse(merged.isNameUncertain)
        XCTAssertNil(merged.printingConfidence)
    }

    func testTwoUncertainCopiesKeepTheRowsOwnConfidence() {
        let row = item(confidence: 0.6)
        row.addCopies(1, of: item(confidence: 0.15, name: true))
        XCTAssertTrue(row.isPrintingUncertain)
        XCTAssertFalse(row.isNameUncertain)
        XCTAssertEqual(row.printingConfidence, 0.6)
    }

    private func item(confidence: Double?, name: Bool = false) -> CollectionItem {
        let item = Fixture.item(1)
        item.isPrintingUncertain = true
        item.isNameUncertain = name
        item.printingConfidence = confidence
        return item
    }

#if DEBUG
    func testAClearerLeadOverTheNextPrintingIsMoreConfident() {
        XCTAssertEqual(choice(printing: 0.1).printingConfidence, 0.2)
        XCTAssertEqual(choice(printing: 0.25).printingConfidence, 0.6)
        XCTAssertEqual(choice(printing: 0.5).printingConfidence, 0.9)
    }

    func testAnUnreadNameLowersTheConfidence() {
        XCTAssertEqual(choice(printing: 0.5, isNameSure: false, name: 0.5).printingConfidence, 0.75)
        XCTAssertEqual(choice(printing: 0.3, isNameSure: false, name: 2).printingConfidence, 0.5)
        XCTAssertEqual(choice(printing: 0.1, isNameSure: false, name: 2).printingConfidence, 0.15)
        XCTAssertEqual(choice(printing: 9, isNameSure: false, name: 0.4).printingConfidence, 0.05)
    }

    func testOnlyUnsurePrintingsHaveAMeasuredConfidence() throws {
        XCTAssertNil(choice(printing: 9, confident: true).printingConfidence)
        XCTAssertNil(choice(printing: 0.1, verdict: .unlisted).printingConfidence, "It claims no printing")
        let result = OfflineRecognition(
            choice: choice(printing: 0.3), text: OfflineText(), seconds: [:], repeatMatch: nil, details: nil)
        XCTAssertEqual(CollectionItem(from: try result.card(automatic: true)).printingConfidence, 0.6)
    }

    private func choice(
        printing: Double, isNameSure: Bool = true, name: Double = 3, confident: Bool = false,
        verdict: OfflineVerdict = .match
    ) -> OfflineChoice {
        let row = OfflineCatalogRow(
            id: "example", name: "Storm Crow", set: "abc", collectorNumber: "7", artist: "", year: 2020,
            promo: false, odd: false, foil: nil)
        return OfflineChoice(
            row: row, confident: confident, nameScore: 1, nameMargin: name, printingMargin: printing, listMark: nil,
            foil: nil, verdict: verdict, isNameSure: isNameSure)
    }
#endif
}
