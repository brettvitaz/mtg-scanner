import CoreGraphics

/// Tells two overlapping cards from one split card by their text, as both can have the same outline.
enum CropPrintedText {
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
        lines.contains(where: isTypeOfNoSplitCard)
            || lines.filter(isSetLine).count > 1
            || Set(lines.compactMap(collectorNumber)).count > 1
    }

    /// Every split card is an instant, a sorcery or a Room. The card on top can cover the start of the other's type,
    /// as in "egendary Creature - Angel".
    private static func isTypeOfNoSplitCard(_ line: String) -> Bool {
        let line = line.replacing(#/ ?[-–—•] ?/#, with: "-")
        let type = #/([A-Za-z]+ )?(Artifact|Creature|Planeswalker|Land|Battle)( (Artifact|Creature|Land))*(-.*)?/#
        let enchantment = #/([A-Za-z]+ )?Enchantment-(Aura|Saga|Class|Curse|Shrine|Case).*/#
        return line.wholeMatch(of: type) != nil || line.wholeMatch(of: enchantment) != nil
    }

    /// As in "UMA • EN". Since 2015 a split card has one such line, and older ones have none.
    private static func isSetLine(_ line: String) -> Bool {
        line.firstMatch(of: #/\b[A-Z0-9]{3} ?[^A-Za-z0-9 ]? ?EN\b/#) != nil
    }

    /// As in "051/254" or "R 0166". Both halves of an older split card have the same number.
    private static func collectorNumber(_ line: String) -> Int? {
        let fraction = #/(?:.*[^0-9])?([0-9]{2,4}) ?/ ?[0-9]{2,3}(?:[^0-9].*)?/#
        let fourDigits = #/(?:[A-Z] ?)?0([0-9]{3})(?:[^0-9].*)?/#
        let digits = line.wholeMatch(of: fraction)?.output.1 ?? line.wholeMatch(of: fourDigits)?.output.1
        return digits.flatMap { Int($0) }
    }
}
