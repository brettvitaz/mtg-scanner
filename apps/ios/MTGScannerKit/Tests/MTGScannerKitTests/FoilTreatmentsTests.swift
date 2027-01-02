import XCTest
@testable import MTGScannerKit

final class FoilTreatmentsTests: XCTestCase {
    private let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        super.tearDown()
    }

    func testOnlyFoilCopiesShowTheTreatment() throws {
        let treatments = try treatments(from: #"{"surgefoil":["a1"],"etched":["b2"]}"#)
        XCTAssertEqual(treatments.treatment(scryfallId: "a1", isFoil: true), .surge)
        XCTAssertEqual(treatments.treatment(scryfallId: "B2", isFoil: true), .etched)
        XCTAssertNil(treatments.treatment(scryfallId: "a1", isFoil: false), "Many are also sold non-foil")
        XCTAssertNil(treatments.treatment(scryfallId: "c3", isFoil: true))
        XCTAssertNil(treatments.treatment(scryfallId: nil, isFoil: true))
    }

    func testTheFinishIsSpelledOut() throws {
        let treatments = try treatments(from: #"{"surgefoil":["a1"]}"#)
        XCTAssertEqual(treatments.finishName(scryfallId: "a1", isFoil: true), "Surge foil")
        XCTAssertEqual(treatments.finishName(scryfallId: "a1", isFoil: false), "Non-foil")
        XCTAssertEqual(treatments.finishName(scryfallId: nil, isFoil: true), "Foil")
    }

    func testATreatmentFromNewerCardDataDoesNotHideTheOthers() throws {
        let treatments = try treatments(from: #"{"sparklefoil":["a1"],"halofoil":["b2"]}"#)
        XCTAssertEqual(treatments.finishName(scryfallId: "a1", isFoil: true), "Foil")
        XCTAssertEqual(treatments.treatment(scryfallId: "b2", isFoil: true), .halo)
    }

    func testEtchedIsAChoiceOnlyForListedPrintings() throws {
        let treatments = try treatments(from: #"{"foil_or_etched":["a1"],"etched":["b2"]}"#)
        XCTAssertTrue(treatments.hasEtchedChoice(scryfallId: "A1"))
        XCTAssertFalse(treatments.hasEtchedChoice(scryfallId: "b2"), "Comes only in etched")
        XCTAssertFalse(treatments.hasEtchedChoice(scryfallId: nil))
        XCTAssertEqual(treatments.finishName(scryfallId: "a1", isFoil: true), "Foil")
        XCTAssertEqual(treatments.finishName(scryfallId: "a1", isFoil: true, isEtched: true), "Etched foil")
        XCTAssertEqual(treatments.finishName(scryfallId: "a1", isFoil: false, isEtched: true), "Non-foil")
    }

    func testMissingDataLeavesOrdinaryFoil() {
        XCTAssertEqual(FoilTreatments(url: url).finishName(scryfallId: "a1", isFoil: true), "Foil")
    }

    @MainActor
    func testTheDetailPageFollowsTheShownFinish() {
        let card = RecognizedCard(title: "Szarekh", foil: true, scryfallId: "a1")
        let model = CardDetailViewModel(card: card, cropImage: nil)
        model.treatments = FoilTreatments(lists: ["surgefoil": ["a1"]])
        XCTAssertEqual(model.finishName, "Surge foil")
        model.editFoil = false
        XCTAssertEqual(model.finishName, "Non-foil")
    }

    @MainActor
    func testAnEtchedCardNeverLinksToTheOrdinaryFoil() {
        let item = CollectionItem(title: "A", edition: "", foil: true, scryfallId: "a1")
        item.cardKingdomUrl = "https://example.com/foil"
        var card = item.toRecognizedCard()
        card.isEtched = true
        let model = CardDetailViewModel(card: card, cropImage: nil)
        XCTAssertNil(model.displayCardKingdomUrl)
        model.cardPrice = CardPrice(priceRetail: nil, qtyRetail: nil, priceBuy: nil, qtyBuying: nil,
                                    url: "https://example.com/etched")
        XCTAssertEqual(model.displayCardKingdomUrl?.absoluteString, "https://example.com/etched")
        model.editFoil = false
        XCTAssertEqual(model.displayCardKingdomUrl?.absoluteString, "https://example.com/foil")
    }

    private func treatments(from json: String) throws -> FoilTreatments {
        try Data(json.utf8).write(to: url)
        return FoilTreatments(url: url)
    }
}
