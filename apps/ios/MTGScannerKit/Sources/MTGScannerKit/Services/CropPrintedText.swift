import CoreGraphics
import Vision

/// Tells two overlapping cards from one split card by their text, as both can have the same outline.
enum CropPrintedText {
    /// `image` stands upright like a split card, whose text runs along its long side. An ordinary card that was taken
    /// for a split card has its text across, and is one card. When the text can't be read, it counts as two cards,
    /// because half a split card too many is better than a lost card.
    static func showsTwoCards(_ image: CGImage) -> Bool {
        showsTwoCards(image, read: CropOrientation.readLines)
    }

    static func showsTwoCards(
        _ image: CGImage, read: (CGImage) throws -> [VNRecognizedTextObservation]
    ) -> Bool {
        guard let lines = try? read(image) else { return true }
        let sideways = lines.filter {
            $0.boundingBox.height * CGFloat(image.height) > $0.boundingBox.width * CGFloat(image.width)
        }
        return showsTwoCards(sideways.compactMap { $0.topCandidates(1).first?.string })
    }

    static func showsTwoCards(_ lines: [String]) -> Bool {
        let numbersOfTotal = lines.compactMap(numberOfTotal), numbersAfterRarity = lines.compactMap(numberAfterRarity)
        return lines.contains(where: isTypeOfNoSplitCard)
            || lines.filter(isSetLine).count > 1
            // A card has one kind of number.
            || !numbersOfTotal.isEmpty && !numbersAfterRarity.isEmpty
            || showDifferentNumbers(numbersOfTotal)
            || showDifferentNumbers(numbersAfterRarity)
    }

    /// Every split card is an instant, a sorcery or a Room. The card on top can cover the start of the other's type,
    /// as in "egendary Creature - Angel". A Battle's type runs along its own long side, so it shows nothing.
    private static func isTypeOfNoSplitCard(_ line: String) -> Bool {
        let line = line.replacing(#/ ?[-–—•] ?/#, with: "-")
        let type = #/([A-Za-z]+ )?(Artifact|Creature|Planeswalker|Land)( (Artifact|Creature|Land))*(-.*)?/#
        let enchantment = #/([A-Za-z]+ )?Enchantment-(Aura|Saga|Class|Curse|Shrine|Case).*/#
        return line.wholeMatch(of: type) != nil || line.wholeMatch(of: enchantment) != nil
    }

    /// As in "UMA • EN". Since 2015 a split card has one such line, and older ones have none. An artist's name such as
    /// "KAREN SMITH" is no set line.
    private static func isSetLine(_ line: String) -> Bool {
        line.firstMatch(of: #/\b[A-Z0-9]{3}( ?[^A-Za-z0-9 ] ?| )EN\b/#) != nil
    }

    /// Both halves of an older split card have the same number, but one digit is often misread or missing, as in
    /// "133/150" or "35/150" for "135/150". So two numbers differ only when two of their digits do.
    private static func showDifferentNumbers(_ numbers: [Int]) -> Bool {
        func differ(_ one: Int, _ other: Int) -> Bool {
            [1, 10, 100, 1000].filter { one / $0 % 10 != other / $0 % 10 }.count > 1
        }
        return numbers.contains { number in numbers.contains { differ(number, $0) } }
    }

    /// As in "051/254".
    private static func numberOfTotal(_ line: String) -> Int? {
        line.wholeMatch(of: #/(?:.*[^0-9])?([0-9]{2,4}) ?/ ?[0-9]{2,3}(?:[^0-9].*)?/#).flatMap { Int($0.output.1) }
    }

    /// As in "R 0166", on a line of its own. Anything else can be a misread year, as in "0013W" for "2013 Wizards of
    /// the Coast".
    private static func numberAfterRarity(_ line: String) -> Int? {
        line.wholeMatch(of: #/[A-Z] ?0([0-9]{3})/#).flatMap { Int($0.output.1) }
    }
}
