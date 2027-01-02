import CoreGraphics
import Vision

/// Tells two overlapping cards from one split card by their text, as both can have the same outline.
enum CropPrintedText {
    enum Content { case twoCards, splitCard, unclear }

    /// `image` stands upright like a split card, whose text runs along its long side. An ordinary card that was taken
    /// for a split card has its text across, and is one card.
    static func content(of image: CGImage) -> Content {
        let lines = (try? CropOrientation.readLines(in: image)) ?? []
        let sideways = lines.filter {
            $0.boundingBox.height * CGFloat(image.height) > $0.boundingBox.width * CGFloat(image.width)
        }
        func text(_ lines: [VNRecognizedTextObservation]) -> [String] {
            lines.compactMap { $0.topCandidates(1).first?.string }
        }
        return content(
            text(sideways.filter { $0.boundingBox.midY < 0.5 }), text(sideways.filter { $0.boundingBox.midY >= 0.5 })
        )
    }

    /// Two instants side by side look much like a split card, so only what no pair of cards has proves one.
    static func content(_ half: [String], _ otherHalf: [String]) -> Content {
        let lines = half + otherHalf
        if showsTwoCards(lines) { return .twoCards }
        let isSplitCard = lines.contains(where: isOnlyOnSplitCards)
            || haveSameNumber(half, otherHalf) && !areCopies(half, otherHalf)
        return isSplitCard ? .splitCard : .unclear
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

    /// As in "Fuse (You may cast one or both halves of this card from your hand.)" and "Enchantment — Room".
    private static func isOnlyOnSplitCards(_ line: String) -> Bool {
        line.firstMatch(of: #/one or both halves|cast either half|^Enchantment ?[-–—•] ?Room\b/#) != nil
    }

    /// As in "135/156" under both halves of an older split card.
    private static func haveSameNumber(_ half: [String], _ otherHalf: [String]) -> Bool {
        func numbers(_ lines: [String]) -> Set<Substring> {
            Set(lines.compactMap { $0.firstMatch(of: #/\b[0-9]{2,3}/[0-9]{3}\b/#)?.output })
        }
        return !numbers(half).isDisjoint(with: numbers(otherHalf))
    }

    /// Two copies of one card have the same number too, but also the same name and text. Halves of a split card share
    /// no more than the artist.
    private static func areCopies(_ half: [String], _ otherHalf: [String]) -> Bool {
        func text(_ lines: [String]) -> Set<String> {
            let starts = lines.filter { !$0.contains(where: \.isNumber) }
                .map { String($0.lowercased().filter(\.isLetter).prefix(8)) }
            return Set(starts).subtracting(["instant", "sorcery", ""])
        }
        return text(half).intersection(text(otherHalf)).count > 1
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
    /// "133/150", "35/150" or "13/150" for "135/150". So two numbers differ only when one digit doesn't explain it.
    private static func showDifferentNumbers(_ numbers: [Int]) -> Bool {
        func differ(_ one: Int, _ other: Int) -> Bool {
            let digits = [Array(String(one)), Array(String(other))].sorted { $0.count < $1.count }
            let (short, long) = (digits[0], digits[1])
            guard long.count > short.count else { return zip(short, long).filter { $0 != $1 }.count > 1 }
            return !long.indices.contains { index in
                var rest = long
                rest.remove(at: index)
                return rest == short
            }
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
