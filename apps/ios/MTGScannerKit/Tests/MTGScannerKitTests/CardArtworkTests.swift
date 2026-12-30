import XCTest
@testable import MTGScannerKit

final class CardArtworkTests: XCTestCase {
    private let id = "e3285e6b-3e79-4d7c-bf96-d920f973b122"
    private var built: String { "https://api.scryfall.com/cards/\(id)?format=image&version=normal" }

    func testASavedLinkIsUsedAsItIs() {
        XCTAssertEqual(
            CardArtwork.url(saved: "https://example.com/a.png", scryfallId: id)?.absoluteString,
            "https://example.com/a.png")
    }

    func testALocallyScannedCardGetsItsLinkFromItsScryfallID() {
        XCTAssertEqual(CardArtwork.url(saved: nil, scryfallId: id)?.absoluteString, built)
        XCTAssertEqual(CardArtwork.url(saved: "", scryfallId: id)?.absoluteString, built)
    }

    func testAnUnidentifiedCardHasNoArtwork() {
        XCTAssertNil(CardArtwork.url(saved: nil, scryfallId: nil))
        XCTAssertNil(CardArtwork.url(saved: nil, scryfallId: "../search?q=x"))
    }

    @MainActor
    func testEveryScreenUsesTheSameArtwork() {
        let item = CollectionItem(title: "Lightning Bolt", edition: "Magic 2010", scryfallId: id)
        XCTAssertEqual(item.artworkURL?.absoluteString, built)
        XCTAssertEqual(CardPrinting(card: item.toRecognizedCard()).artworkURL?.absoluteString, built)
        let detail = CardDetailViewModel(card: item.toRecognizedCard(), cropImage: nil)
        XCTAssertEqual(detail.displayImageUrl?.absoluteString, built)
    }
}
