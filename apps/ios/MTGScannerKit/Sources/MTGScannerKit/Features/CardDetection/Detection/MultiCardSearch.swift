import CoreGraphics

/// Finds every complete card in a photo, such as a binder page or cards spread on a table.
///
/// The card model sees each picture at 640 by 640, so the cards on a whole binder page are too small
/// for it. The photo is therefore also searched in overlapping tiles. All rectangles here are in
/// pixels with a top-left origin.
enum MultiCardSearch {
    struct Candidate {
        let rect: CGRect
        let confidence: CGFloat
    }

    /// Tile sides relative to the photo's short side. A card up to half a tile long is whole in some tile.
    static let tileScales: [CGFloat] = [1.0, 0.6]
    /// A box this close to a tile's inner edge is probably a card cut by the tile.
    private static let tileEdgeMargin: CGFloat = 0.012
    private static let minimumAspect: CGFloat = 0.5
    /// Two boxes that share more than this part of the smaller one can't both be cards.
    static let maximumOverlap: CGFloat = 0.3
    private static let sameBoxIoU: CGFloat = 0.8
    /// Shortest side, relative to a typical whole card's, that still counts as whole at the photo's edge.
    private static let wholeCardSide: CGFloat = 0.88

    /// The whole photo, followed by the square tiles.
    static func regions(for size: CGSize, shortSide: CGFloat) -> [CGRect] {
        let photo = CGRect(origin: .zero, size: size)
        let tiles = tileScales.flatMap { scale -> [CGRect] in
            let side = (shortSide * scale).rounded(.down)
            return starts(length: size.height, side: side).flatMap { y in
                starts(length: size.width, side: side).map { CGRect(x: $0, y: y, width: side, height: side) }
            }
        }
        return [photo] + tiles.filter { $0 != photo }
    }

    /// Converts the model's normalized boxes for `region` and drops those cut by a tile edge.
    static func candidates(boxes: [CardBoundingBox], in region: CGRect, photo: CGSize) -> [Candidate] {
        boxes.compactMap { box in
            let rect = CGRect(
                x: region.minX + box.rect.minX * region.width,
                y: region.minY + box.rect.minY * region.height,
                width: box.rect.width * region.width,
                height: box.rect.height * region.height
            )
            guard !isCut(rect, by: region, photo: photo) else { return nil }
            return Candidate(rect: rect, confidence: CGFloat(box.confidence))
        }
    }

    /// A square around `box`, `scale` times its longer side, moved to stay inside the photo. It is less than
    /// square when the card nearly fills the photo, so that the whole card stays in view.
    static func closeUp(of box: CGRect, scale: CGFloat, photo: CGSize) -> CGRect {
        let side = max(box.width, box.height) * scale
        let width = min(side, photo.width), height = min(side, photo.height)
        let x = min(max(box.midX - width / 2, 0), photo.width - width)
        let y = min(max(box.midY - height / 2, 0), photo.height - height)
        return CGRect(x: x, y: y, width: width, height: height).integral
    }

    /// Close-up sizes tried in turn; some cards are only found at one of them.
    static let closeUpScales: [CGFloat] = [1.4, 1.8]
    static let confirmingConfidence: CGFloat = 0.6
    /// Asked of boxes that only a turned photo shows, where furniture passes more often.
    static let strictConfidence: CGFloat = 0.8
    /// Enough for a box as large as the cards around it.
    static let neighborConfidence: CGFloat = 0.45
    private static let confirmingIoU: CGFloat = 0.85
    /// Enough when a close-up is sure. The box of a partly covered card often takes in the covered part, and the
    /// close-up shows only the rest.
    private static let sureIoU: CGFloat = 0.75

    /// True when a close-up shows the same card. Wood grain and other false boxes rarely pass this.
    static func confirms(_ closeUp: [Candidate], box: CGRect, confidence: CGFloat) -> Bool {
        closeUp.contains {
            let isSure = confidence < strictConfidence && $0.confidence >= strictConfidence
            return $0.confidence >= confidence
                && RectangleFilter.iou($0.rect, box) >= (isSure ? sureIoU : confirmingIoU)
        }
    }

    /// Wide enough for a page photographed at an angle.
    private static let typicalAreaRatio: ClosedRange<CGFloat> = 0.5...2.0

    /// Cards in one photo are about the same size. With three or more, much larger or smaller boxes go. A larger
    /// one stays when `isSurelyCard` holds, as it may lie closer to the camera.
    static func droppingOddSizes(_ rects: [CGRect], unlessLarger isSurelyCard: (CGRect) -> Bool) -> [CGRect] {
        guard rects.count >= 3 else { return rects }
        let areas = rects.map(area)
        return rects.filter {
            isTypicalArea(area($0), among: areas) || (isLarger(area($0), than: areas) && isSurelyCard($0))
        }
    }

    static func isTypicalArea(_ cardArea: CGFloat, among areas: [CGFloat]) -> Bool {
        areas.isEmpty || typicalAreaRatio.contains(cardArea / median(areas))
    }

    /// True for a card much closer to the camera than the others.
    static func isLarger(_ cardArea: CGFloat, than areas: [CGFloat]) -> Bool {
        !areas.isEmpty && cardArea / median(areas) > typicalAreaRatio.upperBound
    }

    /// Cards on one binder page differ less than cards in one photo.
    private static let sameAreaRatio: ClosedRange<CGFloat> = 0.75...1.35

    /// Needs three cards, as two may be the halves of one split card.
    static func isSameSize(_ card: CGRect, as cards: [CGRect]) -> Bool {
        cards.count >= 3 && isSameSize(area(card), as: cards.map(area))
    }

    static func isSameSize(_ cardArea: CGFloat, as areas: [CGFloat]) -> Bool {
        !areas.isEmpty && sameAreaRatio.contains(cardArea / median(areas))
    }

    /// Compares with the largest of `areas`, as some may be halves of cards.
    static func isLargerThanSameSize(_ cardArea: CGFloat, as areas: [CGFloat]) -> Bool {
        areas.max().map { cardArea / $0 > sameAreaRatio.upperBound } ?? false
    }

    private static let halfAreaRatio: ClosedRange<CGFloat> = 0.35...0.7

    /// Each half of a split card has a card's shape at half the size.
    static func isHalfArea(_ cardArea: CGFloat, among areas: [CGFloat]) -> Bool {
        !areas.isEmpty && halfAreaRatio.contains(cardArea / median(areas))
    }

    /// Half a split card that leans has a box up to about 0.8 times as large as an upright card's.
    private static let wholeCardArea: CGFloat = 0.85

    /// True for a card as large as the others, which can't be half of a split card.
    static func isAsLarge(_ cardArea: CGFloat, as areas: [CGFloat]) -> Bool {
        !areas.isEmpty && cardArea / median(areas) > wholeCardArea
    }

    /// Room for the other half on either side of `half`.
    static func splitCardRegion(around half: CGRect) -> CGRect {
        half.width > half.height
            ? half.insetBy(dx: -half.width * 0.12, dy: -half.height * 1.25)
            : half.insetBy(dx: -half.width * 1.25, dy: -half.height * 0.12)
    }

    /// Where the other card of a pair lies, as large as `half` and at the other end.
    static func otherHalf(of pair: CGRect, besides half: CGRect) -> CGRect {
        half.width > half.height
            ? CGRect(x: half.minX, y: half.midY < pair.midY ? pair.maxY - half.height : pair.minY,
                     width: half.width, height: half.height)
            : CGRect(x: half.midX < pair.midX ? pair.maxX - half.width : pair.minX, y: half.minY,
                     width: half.width, height: half.height)
    }

    /// True when `card` is as wide as `half` and about twice as long, with the half at one end.
    /// Two cards side by side in a binder have a gap between them, so an outline around both is longer and wider.
    static func isSplitCard(_ card: CGRect, withHalf half: CGRect) -> Bool {
        let isWide = half.width > half.height
        let sameSide = isWide ? card.width / half.width : card.height / half.height
        let doubledSide = isWide ? card.height / half.height : card.width / half.width
        return (0.85...1.1).contains(sameSide) && (1.7...2.15).contains(doubledSide) && overlap(card, half) > 0.85
    }

    static func isTypicalArea(_ card: CGRect, among cards: [CGRect]) -> Bool {
        isTypicalArea(area(card), among: cards.map(area))
    }

    /// Picks one box per card. `isInside` is false for a box that reaches the photo's edge.
    static func select(_ candidates: [Candidate], isInside: (CGRect) -> Bool) -> [Candidate] {
        let cardShaped = candidates.filter { aspect($0.rect) > minimumAspect }
        let ranked = cardShaped
            .map { (candidate: $0, score: score($0, among: cardShaped)) }
            .sorted { $0.score > $1.score }
            .map(\.candidate)
        var kept: [Candidate] = []
        for candidate in ranked where !kept.contains(where: { overlap($0.rect, candidate.rect) >= maximumOverlap }) {
            kept.append(candidate)
        }
        return droppingPartialCards(kept, size: \.rect.size) { isInside($0.rect) }
    }

    /// Drops cards cut off by the photo's edge, unless nothing else was found.
    static func droppingPartialCards<Card>(
        _ cards: [Card], size: (Card) -> CGSize, isInside: (Card) -> Bool
    ) -> [Card] {
        let whole = cards.filter(isInside).map(size)
        guard !whole.isEmpty else { return cards }
        let short = median(whole.map { min($0.width, $0.height) }) * wholeCardSide
        let long = median(whole.map { max($0.width, $0.height) }) * wholeCardSide
        return cards.filter { card in
            let size = size(card)
            return isInside(card) || (min(size.width, size.height) >= short && max(size.width, size.height) >= long)
        }
    }

    /// The part of the smaller rectangle that the other one covers.
    static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let shared = a.intersection(b)
        let smaller = min(area(a), area(b))
        guard !shared.isNull, smaller > 0 else { return 0 }
        return area(shared) / smaller
    }

    static func aspect(_ rect: CGRect) -> CGFloat {
        let long = max(rect.width, rect.height)
        return long > 0 ? min(rect.width, rect.height) / long : 0
    }

    /// The turn in degrees that most of `turns` are close to.
    static func commonTurn(_ turns: [CGFloat]) -> CGFloat {
        func agreeing(with turn: CGFloat) -> Int {
            turns.filter { abs(($0 - turn).remainder(dividingBy: 360)) < 45 }.count
        }
        return turns.max { agreeing(with: $0) < agreeing(with: $1) } ?? 0
    }

    /// Groups cards whose centers are within half a card's height into one row.
    static func readingOrder(_ rects: [CGRect]) -> [CGRect] {
        var rows: [[CGRect]] = []
        for rect in rects.sorted(by: { $0.midY < $1.midY }) {
            if let first = rows.last?.first, rect.midY - first.midY < min(first.height, rect.height) / 2 {
                rows[rows.count - 1].append(rect)
            } else {
                rows.append([rect])
            }
        }
        return rows.flatMap { $0.sorted { $0.minX < $1.minX } }
    }
}

private extension MultiCardSearch {
    /// Evenly spaced starts, with neighboring tiles overlapping by at least half.
    static func starts(length: CGFloat, side: CGFloat) -> [CGFloat] {
        guard side > 0, length > side else { return [0] }
        let steps = ((length - side) / (side / 2)).rounded(.up)
        return (0...Int(steps)).map { (CGFloat($0) * (length - side) / steps).rounded(.down) }
    }

    static func isCut(_ rect: CGRect, by region: CGRect, photo: CGSize) -> Bool {
        let margin = region.width * tileEdgeMargin
        return (region.minX > 0 && rect.minX < region.minX + margin)
            || (region.minY > 0 && rect.minY < region.minY + margin)
            || (region.maxX < photo.width && rect.maxX > region.maxX - margin)
            || (region.maxY < photo.height && rect.maxY > region.maxY - margin)
    }

    /// Boxes found in several tiles with a card's shape win over one-off boxes that span two cards.
    static func score(_ candidate: Candidate, among all: [Candidate]) -> CGFloat {
        let support = all.reduce(0) { sum, other in
            RectangleFilter.iou(candidate.rect, other.rect) > sameBoxIoU ? sum + other.confidence : sum
        }
        return support * (1 - abs(aspect(candidate.rect) - RectangleFilter.targetAspectRatio))
    }

    static func median(_ values: [CGFloat]) -> CGFloat {
        values.sorted()[values.count / 2]
    }

    static func area(_ rect: CGRect) -> CGFloat {
        rect.width * rect.height
    }
}
