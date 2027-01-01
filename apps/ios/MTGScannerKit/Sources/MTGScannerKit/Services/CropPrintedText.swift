import CoreGraphics

/// Tells two overlapping cards from one split card by their text, as both can have the same outline.
enum CropPrintedText {
    /// Every split card is an instant, a sorcery or a Room. The card on top can cover the start of the other's type,
    /// as in "egendary Creature - Angel".
    private static let otherType =
        #/([A-Za-z]+ )?(Artifact|Creature|Planeswalker|Land|Battle)( (Artifact|Creature|Land))*( ?[-–—•] ?[A-Z].*)?/#
    private static let otherEnchantment = #/([A-Za-z]+ )?Enchantment ?[-–—•] ?(Aura|Saga|Class|Curse|Shrine|Case).*/#
    /// As in "UMA • EN". Since 2015 a split card has one such line, and older ones have none.
    private static let setLine = #/.*\b[A-Z0-9]{3} ?[^A-Za-z0-9 ]? ?EN\b.*/#
    /// As in "051/254" or "R 0166". Both halves of an older split card have the same number.
    private static let fraction = #/(?:.*[^0-9])?([0-9]{2,4}) ?/ ?[0-9]{2,3}(?:[^0-9].*)?/#
    private static let fourDigits = #/(?:[A-Z] ?)?0([0-9]{3})(?:[^0-9].*)?/#

    /// `image` stands upright like a split card, whose text runs along its long side. An ordinary card that was taken
    /// for a split card has its text across, and is one card.
    static func showsTwoCards(_ image: CGImage) -> Bool {
        let lines = (try? CropOrientation.readLines(in: image)) ?? []
        let sideways = lines.filter {
            $0.boundingBox.height * CGFloat(image.height) > $0.boundingBox.width * CGFloat(image.width)
        }
        return showsTwoCards(sideways.compactMap { $0.topCandidates(1).first?.string })
    }

    static func showsTwoCards(_ lines: [String]) -> Bool {
        lines.contains { $0.wholeMatch(of: otherType) != nil || $0.wholeMatch(of: otherEnchantment) != nil }
            || lines.filter { $0.wholeMatch(of: setLine) != nil }.count > 1
            || Set(lines.compactMap(collectorNumber)).count > 1
    }

    private static func collectorNumber(_ line: String) -> Int? {
        let digits = line.wholeMatch(of: fraction)?.output.1 ?? line.wholeMatch(of: fourDigits)?.output.1
        return digits.flatMap { Int($0) }
    }
}
