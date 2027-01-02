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
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "013/249", "Instant", "135/249"]))
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "R 0013", "Sorcery", "C 0135"]))
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "R 0482", "Sorcery", "the Coast, Inc. 32/301"]))
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "UMA•EN I", "Sorcery", "MSH • EN N WEI GUAN"]))
    }

    func testOnlyTextThatNoOtherCardHasProvesASplitCard() {
        let halves = ["Wear", "Instant", "Destroy target artifact.", "Tear", "Instant", "Destroy target enchantment."]
        XCTAssertEqual(CropPrintedText.content(halves), .unclear)
        XCTAssertEqual(
            CropPrintedText.content(halves + ["Fuse (You may cast one or both halves of this card"]), .splitCard
        )
        XCTAssertEqual(CropPrintedText.content(["Enchantment — Room", "Enchantment - Room"]), .splitCard)
        XCTAssertEqual(CropPrintedText.content(["051/156", "Enchantment - Room", "135/156"]), .twoCards)
    }

    func testTheSameNumberDoesNotProveASplitCard() {
        // Two cards from different sets.
        XCTAssertEqual(CropPrintedText.content([
            "Lightning Bolt", "Instant", "146/249", "Incinerate", "Instant", "146/249"
        ]), .unclear)
        // Two copies, one of them with glare.
        XCTAssertEqual(CropPrintedText.content([
            "Lightning Bolt", "Instant", "Lightning Bolt deals 3 damage", "146/249", "Instant", "146/249"
        ]), .unclear)
    }
}
