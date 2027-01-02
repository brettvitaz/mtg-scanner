import XCTest
@testable import MTGScannerKit

/// The lines are as Vision read them, with its mistakes.
final class CropPrintedTextTests: XCTestCase {
    func testTypesThatSplitCardsNeverHaveShowTwoCards() {
        for type in [
            "Creature - Human Shaman", "Legendary Planeswalker - Liliana", "Enchantment — Aura", "Artifact", "Land",
            // The other card covers the start.
            "egendary Creature - Angel"
        ] {
            XCTAssertTrue(CropPrintedText.showsTwoCards(["Dig Through Time", "Instant", type]), type)
        }
    }

    func testSplitCardsAreOneCard() {
        for lines in [
            ["Wear", "Instant", "Destroy target artifact.", "Tear", "Instant", "Destroy target enchantment."],
            ["Enchantment — Room", "Enchantment - Room"],
            // Rules text that starts a line with a type.
            ["Sorcery", "lands. Creatures you control", "Creature spells you cast cost less", "Land Fight!"],
            // Older ones have small print under both halves.
            ["128/143", "128/145", "1993-2013 Wizards of the Coast", "1993-2013 Wizards of the Coast"],
            // The year can look like a number, and a digit of the number can be misread or missing.
            ["0013W", "1Wizards of the Coast 135/150"], ["0201a Winux", "1Wizards of the Coast 135/150"],
            ["0501e0", "1Wizards of the Coast 135/150"], ["S0201a", "1Wizards of the Coast 135/150"],
            ["133/150", "135/150"], ["35/150", "135/150"], ["13/150", "135/150"],
            ["15/150", "135/150"], ["C 0013W", "135/150"],
            ["U 0123", "DSK • EN"], ["DSK • EN", "KAREN SMITH", "ALLEN WILLIAMS"],
            // A Battle that was taken for a split card.
            ["Battle — Siege", "MOM • EN"]
        ] {
            XCTAssertFalse(CropPrintedText.showsTwoCards(lines), "\(lines)")
        }
    }

    func testTwoInstantsAreToldApartByTheirSmallPrint() {
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "051/254 R", "Instant", "117/254 #"]))
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "R 0166", "Sorcery", "C 0017"]))
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "R 0482", "Sorcery", "the Coast, Inc. 32/301"]))
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "UMA•EN I", "Sorcery", "MSH • EN N WEI GUAN"]))
    }

    func testOnlyWhatNoPairOfCardsHasProvesASplitCard() {
        let wear = ["Wear", "Instant", "Destroy target artifact."], tear = ["Tear", "Instant", "Destroy target ench"]
        XCTAssertEqual(CropPrintedText.content(wear, tear), .unclear)
        XCTAssertEqual(
            CropPrintedText.content(wear + ["Fuse (You may cast one or both halves of this card"], tear), .splitCard
        )
        XCTAssertEqual(CropPrintedText.content(["Enchantment — Room"], ["Enchantment - Room"]), .splitCard)
        XCTAssertEqual(CropPrintedText.content(wear + ["135/156"], tear + ["Wizards 135/156 R"]), .splitCard)
        XCTAssertEqual(CropPrintedText.content(wear + ["135/156"], tear + ["051/156"]), .twoCards)
    }

    func testTwoCopiesOfACardAreNoSplitCard() {
        let card = ["Counterspell", "Instant", "Counter target spell.", "054/350"]
        XCTAssertEqual(CropPrintedText.content(card, card), .unclear)
    }
}
