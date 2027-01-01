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
            // Older ones have small print under both halves, and a digit can be misread.
            ["128/143", "128/145", "1993-2013 Wizards of the Coast", "1993-2013 Wizards of the Coast"],
            ["U 0123", "DSK • EN"]
        ] {
            XCTAssertFalse(CropPrintedText.showsTwoCards(lines), "\(lines)")
        }
    }

    func testTwoInstantsAreToldApartByTheirSmallPrint() {
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "051/254 R", "Instant", "050/254 #"]))
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "R 0166", "Sorcery", "C 0017"]))
        XCTAssertTrue(CropPrintedText.showsTwoCards(["Instant", "UMA•EN I", "Sorcery", "MSH • EN N WEI GUAN"]))
    }
}
