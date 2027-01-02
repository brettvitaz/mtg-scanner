import CoreGraphics
import OSLog
import UIKit
import Vision

extension CardCropService {
    /// A tile holds fewer distractions than a whole photo, and overlapping tiles confirm each other,
    /// so weaker boxes count here than in live detection.
    static let modelConfidence: Float = 0.4

    /// The bundled card model, loaded on first use. Nil where the bundle has none, such as in package tests.
    static let bundledDetector: CardBoxDetector? = {
        guard let detector = YOLOCardDetector() else {
            Logger(subsystem: "MTGScanner", category: "CardCrop")
                .error("The card model could not be loaded. Photos are searched for rectangles instead.")
            return nil
        }
        return cardBoxDetector(detector)
    }()

    static func cardBoxDetector(_ detector: YOLOCardDetector) -> CardBoxDetector {
        detector.confidenceThreshold = modelConfidence
        nonisolated(unsafe) let detector = detector
        // A photo takes hundreds of pictures, whose memory would otherwise be held until the whole search ends.
        return { picture in autoreleasepool { detector.detect(in: picture) } }
    }

    /// How closely corners found by Vision must match the card model's box.
    private static let minimumCornerMatch: CGFloat = 0.80
    /// The same for cutting the crop out. In real photos, outlines that matched less cut off the card's bottom line.
    private static let minimumCropMatch: CGFloat = 0.87
    private static let cornerSearchMargin: CGFloat = 0.08
    /// How much further out the repeated outline searches look, as a share of the area's size. An edge can come out
    /// far inside the card for one area and right for the next.
    private static let outlineSearchSteps: [CGFloat] = [-0.02, 0.02, 0.04, 0.06]
    /// How much more uneven than the best outline another one may be. Good outlines of one card differ by less.
    private static let unevennessTolerance: CGFloat = 0.08
    /// Relative tolerance on a card's shape, measured in pixels.
    private static let shapeTolerance: CGFloat = 0.15
    /// Two cards that overlap by a fifth have an outline 8% too short for a split card. One seen at a slant can be
    /// as short, so this holds only when both parts were found as cards.
    private static let splitShapeTolerance: CGFloat = 0.06

    /// Turns tried in degrees clockwise. The phone often misjudges which way is up when it points at a table.
    /// The model finds cards that lean up to about 15 degrees.
    private static let turns: [CGFloat] = Array(stride(from: 0, to: 360, by: 30))
    /// The photo as taken wins unless another turn is clearly better.
    private static let unturnedAdvantage: CGFloat = 1.1
    /// Turns that must show a card with unusual art; see `isOutlined`.
    private static let viewsOfUnusualCard = 3
    /// Turns that must show a card when no close-up is sure of it, as happens with cards seen at an angle.
    private static let viewsOfAngledCard = 3
    /// Short side in pixels of the reduced photo that is searched. The model shrinks each tile to 640 anyway.
    private static let searchSide: CGFloat = 1080
    /// The model copes with this much tilt in degrees.
    private static let toleratedTilt: CGFloat = 4

    /// Crops of sideways cards are turned clockwise to stand upright; see `cropCard`.
    private static let sidewaysTurn: CGFloat = 90

    private struct SearchedView {
        let degrees: CGFloat
        let photo: TurnedPhoto
        let cards: [MultiCardSearch.Candidate]

        /// True when this view has a card where `rect` of another picture of the photo is.
        func shows(_ rect: CGRect, of other: TurnedPhoto) -> Bool {
            let center = photo.turnedPoint(other.photoPoint(CGPoint(x: rect.midX, y: rect.midY)))
            return cards.contains {
                hypot($0.rect.midX - center.x, $0.rect.midY - center.y) < min($0.rect.width, $0.rect.height) / 4
            }
        }

        /// True when this view clearly shows a whole card at `rect` in the photo.
        func showsWholeCard(at rect: CGRect) -> Bool {
            cards.contains {
                $0.confidence >= MultiCardSearch.confirmingConfidence && photo.isInsidePhoto($0.rect)
                    && RectangleFilter.iou(photo.photoRect($0.rect), rect) >= 0.75
            }
        }

        /// Halves of an upright split card look like cards from the side.
        var isSideways: Bool { degrees == 90 || degrees == 270 }

        /// True when this view is sure of a card that is exactly one half of the split card at `whole`, in the photo,
        /// and smaller than the cards of `areas`. Close-ups of a split card often show nothing.
        func showsHalf(of whole: CGRect, among areas: [CGFloat]) -> Bool {
            cards.contains {
                $0.confidence >= MultiCardSearch.strictConfidence
                    && MultiCardSearch.isSplitCard(whole, withHalf: photo.photoRect($0.rect))
                    && !MultiCardSearch.isAsLarge(photo.photoArea($0.rect), as: areas)
            }
        }

        /// True when this view is a quarter turn from `other` and has a card twice as large as `half`. Cards
        /// that merely lie side by side or overlap are each as large as the rest. Halves of a split card much
        /// closer to the camera are larger.
        func showsWholeCard(forHalf half: CGRect, in other: SearchedView) -> Bool {
            guard abs(degrees - other.degrees).truncatingRemainder(dividingBy: 180) == 90 else { return false }
            let halfArea = other.photo.photoArea(half)
            let center = photo.turnedPoint(other.photo.photoPoint(CGPoint(x: half.midX, y: half.midY)))
            let rest = cards.filter { !$0.rect.contains(center) }.map { photo.photoArea($0.rect) }
            return cards.contains { whole in
                whole.confidence >= MultiCardSearch.confirmingConfidence
                    && MultiCardSearch.isHalfArea(halfArea, among: [photo.photoArea(whole.rect)])
                    && (rest.isEmpty || MultiCardSearch.isHalfArea(halfArea, among: rest)
                        || MultiCardSearch.isLargerThanSameSize(
                            halfArea, as: rest + other.areas(outside: photo.photoRect(whole.rect))))
            }
        }

        private func areas(outside rect: CGRect) -> [CGFloat] {
            cards.map { photo.photoRect($0.rect) }.filter { !rect.contains(CGPoint(x: $0.midX, y: $0.midY)) }
                .map { $0.width * $0.height }
        }

        /// Cards count by area, so that the two halves of a split card count no more than the whole card.
        var score: CGFloat {
            cards.reduce(0) { $0 + $1.confidence * photo.photoArea($1.rect) }
                * (degrees == 0 ? CardCropService.unturnedAdvantage : 1)
        }
    }

    private struct FoundCard {
        var image: UIImage
        /// Where the card is in the photo, whichever way the photo was turned to find it.
        let center: CGPoint
        /// The card's box in pixels of the photo. It is larger than the card when the card is tilted in it.
        let size: CGSize
        /// The size of the card's own outline, or nil when its corners weren't found.
        let outline: CGSize?
        /// False when the card reaches the photo's edge, so a part of it may be missing.
        let isInsidePhoto: Bool
        /// How far to turn the photo, in degrees clockwise, for the card to stand as in `image`.
        var turn: CGFloat
        /// The same for the sides of its box to be upright.
        let boxTurn: CGFloat

        var area: CGFloat { size.width * size.height }
        var box: CGRect {
            CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        }

        var turnedBox: TurnedBox { TurnedBox(center: center, size: size, degrees: boxTurn) }

        /// True for the whole split card that `other` is one half of.
        func isWhole(ofHalf other: FoundCard) -> Bool {
            covers(other.center) && MultiCardSearch.isHalfArea(other.area, among: [area])
        }

        func covers(_ point: CGPoint) -> Bool {
            // A third of the longer side stays inside the card at any angle. The center of half a split card is
            // a quarter away, and a neighboring card's is at least 0.7 away.
            hypot(point.x - center.x, point.y - center.y) < (area / RectangleFilter.targetAspectRatio).squareRoot() / 3
        }

        var isBack: Bool {
            image.cgImage.map { CardBackCheck.isCardBack($0, isWhole: isInsidePhoto) } ?? false
        }
    }

    /// Crops every complete card the card model finds.
    func modelCrops(from cgImage: CGImage, detect: CardBoxDetector) -> CardCropResult {
        let views = searchedViews(of: cgImage, detect: detect)
        guard var cards = firstMainCards(in: views, of: cgImage, detect: detect) else {
            return CardCropResult(crops: [], detectedCount: 0)
        }
        let mainCount = cards.count
        for view in views {
            cards += autoreleasepool { extraCards(in: view, among: views, of: cgImage, besides: cards, detect: detect) }
        }
        let found = cards
        cards = droppingPartialCards(found, mainCount: mainCount)
        for card in found where !cards.contains(where: { $0.covers(card.center) }) {
            let whole = autoreleasepool {
                wholeCard(insteadOf: card, in: views, of: cgImage, besides: cards, detect: detect)
            }
            if let whole { cards.append(whole) }
        }
        cards = droppingHalves(cards)
        let fronts = cards.filter { !$0.isBack }
        if !fronts.isEmpty { cards = fronts }
        for index in CropOrientation.indicesUpsideDown(in: cards.map(\.image)) {
            cards[index].image = CropOrientation.turnedOver(cards[index].image)
            cards[index].turn += 180
        }
        let crops = readingOrder(cards).map(\.image)
        return CardCropResult(crops: crops, detectedCount: crops.count)
    }

    /// Drops half a split card when the whole one was found too. Two whole cards that touch look the same, but are as
    /// large as the other cards. Half of a split card much closer to the camera is larger than those.
    private func droppingHalves(_ cards: [FoundCard]) -> [FoundCard] {
        let wholes = cards.map { card in cards.first { $0.isWhole(ofHalf: card) } }
        return zip(cards, wholes).filter { card, whole in
            guard let whole else { return true }
            // Other halves don't show how large a card is.
            let rest = zip(cards, wholes).filter { $1 == nil && !whole.covers($0.center) }.map(\.0.area)
            return MultiCardSearch.isSameSize(card.area, as: rest)
        }.map(\.0)
    }

    /// Each view already did this for its own cards, but a card at another angle may be the only one in its view.
    /// Such a card can be tilted in its box, which is then larger than the card, so at the photo's edge only its
    /// outline shows that it is whole. The page's own cards go by their box, as outlines are often short at the edge.
    private func droppingPartialCards(_ cards: [FoundCard], mainCount: Int) -> [FoundCard] {
        let pageTurn = MultiCardSearch.commonTurn(cards.prefix(mainCount).map(\.turn))
        func kept(by size: (FoundCard) -> CGSize) -> Set<Int> {
            Set(MultiCardSearch.droppingPartialCards(
                Array(cards.enumerated()), size: { size($0.element) }, isInside: { $0.element.isInsidePhoto }
            ).map(\.offset))
        }
        let wholeByBox = kept { $0.size }
        let wholeByOutline = kept { $0.outline ?? ($0.isInsidePhoto ? $0.size : .zero) }
        return cards.enumerated().filter { index, card in
            let isOnPage = index < mainCount && abs((card.turn - pageTurn).remainder(dividingBy: 180)) < 45
            return (isOnPage ? wholeByBox : wholeByOutline).contains(index)
        }.map(\.element)
    }

    /// A card that leans in one view has a box much larger than itself, which can reach the photo's edge although the
    /// card doesn't. Another view then shows the card whole, and the smallest box fits it best.
    private func wholeCard(
        insteadOf card: FoundCard, in views: [SearchedView], of cgImage: CGImage, besides cards: [FoundCard],
        detect: CardBoxDetector
    ) -> FoundCard? {
        let boxes = views.flatMap { view in view.cards.map { (view: view, rect: $0.rect) } }.filter { view, rect in
            view.photo.isInsidePhoto(rect)
                && card.covers(view.photo.photoPoint(CGPoint(x: rect.midX, y: rect.midY)))
        }.sorted { $0.view.photo.photoArea($0.rect) < $1.view.photo.photoArea($1.rect) }
        for (view, rect) in boxes {
            let whole = autoreleasepool { () -> FoundCard? in
                guard let photo = TurnedPhoto(cgImage, degrees: view.degrees) else { return nil }
                let box = view.photo.convert(rect, to: photo)
                let isCard = isSeenOften(rect, of: view.photo, in: views) || isConfirmed(box, in: photo, detect: detect)
                return isCard ? foundCard(box, in: photo, from: cgImage) : nil
            }
            if let whole, whole.isInsidePhoto, MultiCardSearch.isTypicalArea(whole.area, among: cards.map(\.area)),
               card.turnedBox.isCovered(by: whole.turnedBox),
               !cards.contains(where: { $0.covers(whole.center) }) { return whole }
        }
        return nil
    }

    private func firstMainCards(
        in views: [SearchedView], of cgImage: CGImage, detect: CardBoxDetector
    ) -> [FoundCard]? {
        for view in views {
            let main = autoreleasepool { mainCards(in: view, among: views, of: cgImage, detect: detect) }
            if let main { return main }
        }
        return nil
    }

    /// The confirmed cards of one view, cut from the full photo, or nil when none are confirmed.
    private func mainCards(
        in view: SearchedView, among views: [SearchedView], of cgImage: CGImage, detect: CardBoxDetector
    ) -> [FoundCard]? {
        let tilt = remainingTilt(in: view)
        guard let photo = TurnedPhoto(cgImage, degrees: view.degrees + tilt) else { return nil }
        let found = tilt == 0
            ? view.cards.map { .init(rect: view.photo.convert($0.rect, to: photo), confidence: $0.confidence) }
            : search(photo, detect: detect)
        let confirmed = found.map(\.rect).filter { isConfirmed($0, in: photo, detect: detect) }
        // Walls and tables rarely look like a card when the photo is upright, but some do when it is turned.
        guard view.degrees == 0 || confirmed.contains(where: {
            isConfirmed($0, in: photo, confidence: MultiCardSearch.strictConfidence, detect: detect)
        }) else { return nil }
        let unusual = found.filter { card in
            guard !confirmed.contains(card.rect), card.confidence >= MultiCardSearch.confirmingConfidence else {
                return false
            }
            if isOutlined(card, in: photo, among: confirmed),
               views.filter({ $0.shows(card.rect, of: photo) }).count >= Self.viewsOfUnusualCard { return true }
            // A box as large as the other cards needs less proof.
            return MultiCardSearch.isSameSize(card.rect, as: confirmed)
                && isConfirmed(card.rect, in: photo, confidence: MultiCardSearch.neighborConfidence, detect: detect)
        }
        let boxesOfCards = MultiCardSearch.droppingOddSizes(confirmed + unusual.map(\.rect)) {
            photo.isInsidePhoto($0)
                && isConfirmed($0, in: photo, confidence: MultiCardSearch.strictConfidence, detect: detect)
        }
        var cards: [FoundCard] = []
        var boxesUnderneath: [CGRect] = []
        for box in boxesOfCards {
            let mayBeHalf = tilt == 0 && (view.isSideways && boxesOfCards.count <= 2
                || views.contains { $0.showsWholeCard(forHalf: photo.convert(box, to: view.photo), in: view) })
            let tolerance = boxesOfCards.contains { MultiCardSearch.isSplitCard($0.union(box), withHalf: box) }
                ? Self.splitShapeTolerance : Self.shapeTolerance
            var whole = mayBeHalf ? splitCard(around: photo.photoRect(box), in: cgImage, tolerance: tolerance) : nil
            if let pair = whole, pair.image.cgImage.map(CropPrintedText.showsTwoCards) == true {
                let other = MultiCardSearch.otherHalf(of: pair.box, besides: photo.photoRect(box))
                boxesUnderneath.append(photo.turnedRect(other))
                whole = nil
            }
            add(whole ?? foundCard(box, in: photo, from: cgImage), to: &cards)
        }
        // The model often sees only one of two overlapping cards.
        for box in boxesUnderneath { add(foundCard(box, in: photo, from: cgImage), to: &cards) }
        return cards.isEmpty ? nil : cards
    }

    private func add(_ card: FoundCard?, to cards: inout [FoundCard]) {
        guard let card, !cards.contains(where: { $0.covers(card.center) }) else { return }
        cards.append(card)
    }

    /// Searches the reduced photo at each turn, best first.
    private func searchedViews(of cgImage: CGImage, detect: CardBoxDetector) -> [SearchedView] {
        let scale = min(1, Self.searchSide / CGFloat(min(cgImage.width, cgImage.height)))
        return Self.turns.compactMap { degrees in
            autoreleasepool {
                guard let photo = TurnedPhoto(cgImage, degrees: degrees, scale: scale) else { return nil }
                let cards = search(photo, detect: detect)
                return cards.isEmpty ? nil : SearchedView(degrees: degrees, photo: photo, cards: cards)
            }
        }.sorted { $0.score > $1.score }
    }

    private func search(_ photo: TurnedPhoto, detect: CardBoxDetector) -> [MultiCardSearch.Candidate] {
        let candidates = MultiCardSearch.regions(for: photo.size, shortSide: photo.shortSide)
            .filter { photo.photoPoint(CGPoint(x: $0.midX, y: $0.midY)).isInside(photo.photoSize) }
            .flatMap { find(in: $0, of: photo, detect: detect) }
        return MultiCardSearch.select(candidates, isInside: photo.isInsidePhoto)
    }

    private func find(
        in region: CGRect, of photo: TurnedPhoto, detect: CardBoxDetector
    ) -> [MultiCardSearch.Candidate] {
        guard let tile = photo.image.cropping(to: region) else { return [] }
        return MultiCardSearch.candidates(boxes: detect(tile), in: region, photo: photo.size)
    }

    private func isConfirmed(
        _ box: CGRect, in photo: TurnedPhoto,
        confidence: CGFloat = MultiCardSearch.confirmingConfidence, detect: CardBoxDetector
    ) -> Bool {
        MultiCardSearch.closeUpScales.contains { scale in
            let region = MultiCardSearch.closeUp(of: box, scale: scale, photo: photo.size)
            let found = find(in: region, of: photo, detect: detect)
            return MultiCardSearch.confirms(found, box: box, confidence: confidence)
        }
    }

    /// The model misses some cards with unusual art close up. One that it saw at several turns, with a clear
    /// outline of the other cards' size, will do.
    private func isOutlined(
        _ card: MultiCardSearch.Candidate, in photo: TurnedPhoto, among confirmed: [CGRect]
    ) -> Bool {
        !confirmed.isEmpty
            && MultiCardSearch.isTypicalArea(card.rect, among: confirmed)
            && photo.isInsidePhoto(card.rect)
            && corners(near: visionBox(card.rect, in: photo.size), in: photo.image, photo: photo.size) != nil
    }

    /// How far the cards still lean in this view, in degrees to turn clockwise.
    private func remainingTilt(in view: SearchedView) -> CGFloat {
        let tilts = view.cards.compactMap { card -> CGFloat? in
            corners(near: visionBox(card.rect, in: view.photo.size), in: view.photo.image, photo: view.photo.size)
                .map { tilt(of: $0, photo: view.photo.size) }
        }.sorted()
        guard !tilts.isEmpty, abs(tilts[tilts.count / 2]) > Self.toleratedTilt else { return 0 }
        return tilts[tilts.count / 2]
    }

    private func tilt(of quad: VNRectangleObservation, photo: CGSize) -> CGFloat {
        let left = CGPoint(x: quad.topLeft.x + quad.bottomLeft.x, y: quad.topLeft.y + quad.bottomLeft.y)
        let right = CGPoint(x: quad.topRight.x + quad.bottomRight.x, y: quad.topRight.y + quad.bottomRight.y)
        return atan2((right.y - left.y) * photo.height, (right.x - left.x) * photo.width) * 180 / .pi
    }

    /// Cards lying at another angle than most, such as one tilted card on a table.
    private func extraCards(
        in view: SearchedView, among views: [SearchedView], of cgImage: CGImage, besides cards: [FoundCard],
        detect: CardBoxDetector
    ) -> [FoundCard] {
        let areas = cards.map(\.area)
        let missed = view.cards.map(\.rect).filter { rect in
            let center = view.photo.photoPoint(CGPoint(x: rect.midX, y: rect.midY))
            let area = view.photo.photoArea(rect)
            return !cards.contains { $0.covers(center) }
                && (MultiCardSearch.isTypicalArea(area, among: areas) || MultiCardSearch.isHalfArea(area, among: areas)
                    || MultiCardSearch.isLarger(area, than: areas) && view.photo.isInsidePhoto(rect))
        }
        guard !missed.isEmpty, let photo = TurnedPhoto(cgImage, degrees: view.degrees) else { return [] }
        var extras: [FoundCard] = []
        for box in missed.map({ view.photo.convert($0, to: photo) }) {
            guard let card = extraCard(box, in: photo, among: views, from: cgImage, areas: areas, detect: detect),
                  MultiCardSearch.isTypicalArea(card.area, among: areas)
                    || MultiCardSearch.isLarger(card.area, than: areas),
                  !(cards + extras).contains(where: { $0.covers(card.center) }) else { continue }
            extras.append(card)
        }
        return extras
    }

    private func extraCard(
        _ box: CGRect, in photo: TurnedPhoto, among views: [SearchedView], from cgImage: CGImage, areas: [CGFloat],
        detect: CardBoxDetector
    ) -> FoundCard? {
        let closeUps = MultiCardSearch.closeUpScales.map { scale in
            find(in: MultiCardSearch.closeUp(of: box, scale: scale, photo: photo.size), of: photo, detect: detect)
        }
        let isSure = closeUps.contains {
            MultiCardSearch.confirms($0, box: box, confidence: MultiCardSearch.strictConfidence)
        }
        let isLikely = isSeenOften(box, of: photo, in: views) && closeUps.contains {
            MultiCardSearch.confirms($0, box: box, confidence: MultiCardSearch.confirmingConfidence)
        }
        // A card closer to the camera. A box this large around two cards can look like a split card.
        if MultiCardSearch.isLarger(photo.photoArea(box), than: areas) {
            return isSure ? foundCard(box, in: photo, from: cgImage) : nil
        }
        // Halves of a split card. The close-up shows their size better than the box, which often takes in a part of
        // the other half.
        for half in closeUps.joined() where half.confidence >= MultiCardSearch.confirmingConfidence
            && MultiCardSearch.overlap(half.rect, box) > 0.85
            && MultiCardSearch.isHalfArea(photo.photoArea(half.rect), among: areas) {
            let halfInPhoto = photo.photoRect(half.rect)
            let whole = splitCard(around: halfInPhoto, in: cgImage, tolerance: Self.shapeTolerance)
                ?? wholeCard(around: halfInPhoto, in: views, of: cgImage)
            if let whole { return whole }
        }
        // Close up, the model often sees half of a split card instead of the whole one.
        let showsHalf = closeUps.joined().contains {
            $0.confidence >= MultiCardSearch.strictConfidence && MultiCardSearch.isSplitCard(box, withHalf: $0.rect)
                && !MultiCardSearch.isAsLarge(photo.photoArea($0.rect), as: areas)
        }
        guard isSure || isLikely || showsHalf
            || views.contains(where: { $0.showsHalf(of: photo.photoRect(box), among: areas) }) else { return nil }
        return foundCard(box, in: photo, from: cgImage)
    }

    private func isSeenOften(_ box: CGRect, of photo: TurnedPhoto, in views: [SearchedView]) -> Bool {
        photo.isInsidePhoto(box)
            && views.filter { $0.showsWholeCard(at: photo.photoRect(box)) }.count >= Self.viewsOfAngledCard
    }

    private func foundCard(_ box: CGRect, in photo: TurnedPhoto, from cgImage: CGImage) -> FoundCard? {
        guard let crop = crop(box: box, from: photo) else { return nil }
        let shape = crop.outline ?? box.size
        return FoundCard(
            image: crop.image, center: photo.photoPoint(CGPoint(x: box.midX, y: box.midY)),
            size: photo.photoSize(box.size), outline: crop.outline.map(photo.photoSize),
            isInsidePhoto: photo.isInsidePhoto(box),
            turn: photo.degrees + (shape.width > shape.height ? Self.sidewaysTurn : 0), boxTurn: photo.degrees
        )
    }

    /// The whole split card, such as Wear // Tear, when `half` is one of its two card-shaped halves.
    private func splitCard(around half: CGRect, in cgImage: CGImage, tolerance: CGFloat) -> FoundCard? {
        let photo = CGSize(width: cgImage.width, height: cgImage.height)
        let region = visionBox(MultiCardSearch.splitCardRegion(around: half), in: photo)
        func isWhole(_ outline: VNRectangleObservation) -> Bool {
            isCardShaped(outline, photo: photo, tolerance: tolerance)
                && MultiCardSearch.isSplitCard(pixelBox(outline.boundingBox, in: photo), withHalf: half)
        }
        func whole(_ outlines: [VNRectangleObservation]) -> VNRectangleObservation? { outlines.first(where: isWhole) }
        // The extra searches only place the edges. Each one is another chance to take two overlapping cards for one.
        guard outline(in: region, of: cgImage, pick: whole) != nil,
              let found = steadyOutline(in: region, of: cgImage, pick: whole) else { return nil }
        // The area shifts with the half's box, so one more search around the whole card settles its edges.
        let settled = steadyCorners(near: found.boundingBox, in: cgImage, photo: photo)
        let outline = settled.flatMap { isWhole($0) ? $0 : nil } ?? found
        guard let image = cropCard(from: cgImage, observation: outline) else { return nil }
        let box = pixelBox(outline.boundingBox, in: photo)
        return FoundCard(
            image: image, center: CGPoint(x: box.midX, y: box.midY),
            size: box.size, outline: box.size, isInsidePhoto: true,
            turn: box.width > box.height ? Self.sidewaysTurn : 0, boxTurn: 0
        )
    }

    /// Searches slightly different areas and returns the outline that the others agree with most. When most areas
    /// show none, the outline in `region` itself has to do. An outline with one corner inside the card has uneven
    /// sides, and several areas can share that mistake. A tilted card has them too, but then in every area.
    private func steadyOutline(
        in region: CGRect, of cgImage: CGImage, pick: ([VNRectangleObservation]) -> VNRectangleObservation?
    ) -> VNRectangleObservation? {
        let first = outline(in: region, of: cgImage, pick: pick)
        let others = Self.outlineSearchSteps.compactMap { step in
            outline(in: region.insetBy(dx: -region.width * step, dy: -region.height * step), of: cgImage, pick: pick)
        }
        let outlines = [first].compactMap { $0 } + others
        guard outlines.count > (Self.outlineSearchSteps.count + 1) / 2 else { return first }
        let photo = CGSize(width: cgImage.width, height: cgImage.height)
        let mostEven = outlines.map { unevenness(of: $0, photo: photo) }.min() ?? 0
        let even = outlines.filter { unevenness(of: $0, photo: photo) <= mostEven + Self.unevennessTolerance }
        func agreement(_ outline: VNRectangleObservation) -> CGFloat {
            even.map { RectangleFilter.iou($0.boundingBox, outline.boundingBox) }.reduce(0, +)
        }
        return even.max { agreement($0) < agreement($1) }
    }

    /// By how much the lengths of opposite sides differ, from 0 to 1.
    private func unevenness(of outline: VNRectangleObservation, photo: CGSize) -> CGFloat {
        func difference(_ one: (CGPoint, CGPoint), _ other: (CGPoint, CGPoint)) -> CGFloat {
            let lengths = [one, other].map { from, end in
                hypot((from.x - end.x) * photo.width, (from.y - end.y) * photo.height)
            }
            return abs(lengths[0] - lengths[1]) / max(lengths[0], lengths[1], 1)
        }
        return max(
            difference((outline.topLeft, outline.topRight), (outline.bottomLeft, outline.bottomRight)),
            difference((outline.topLeft, outline.bottomLeft), (outline.topRight, outline.bottomRight))
        )
    }

    private func outline(
        in region: CGRect, of cgImage: CGImage, pick: ([VNRectangleObservation]) -> VNRectangleObservation?
    ) -> VNRectangleObservation? {
        let area = region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return area.isNull ? nil : pick(runRectangleDetection(in: cgImage, regionOfInterest: area))
    }

    /// The split card that another view shows around `half`, for when its outline isn't found.
    private func wholeCard(around half: CGRect, in views: [SearchedView], of cgImage: CGImage) -> FoundCard? {
        for view in views {
            guard let card = view.cards.first(where: {
                MultiCardSearch.isSplitCard(view.photo.photoRect($0.rect), withHalf: half)
            }), let photo = TurnedPhoto(cgImage, degrees: view.degrees) else { continue }
            return foundCard(view.photo.convert(card.rect, to: photo), in: photo, from: cgImage)
        }
        return nil
    }

    /// Sorts the cards into the page's reading order, going by the way most of them stand.
    private func readingOrder(_ cards: [FoundCard]) -> [FoundCard] {
        let turn = MultiCardSearch.commonTurn(cards.map(\.turn))
        let toUpright = CGAffineTransform(rotationAngle: turn * .pi / 180)
        let boxes = cards.map { card -> CGRect in
            let center = card.center.applying(toUpright)
            let height = (card.area / RectangleFilter.targetAspectRatio).squareRoot()
            return CGRect(x: center.x - height / 2, y: center.y - height / 2, width: height, height: height)
        }
        return MultiCardSearch.readingOrder(boxes).compactMap { box in
            boxes.firstIndex(of: box).map { cards[$0] }
        }
    }

    private func visionBox(_ box: CGRect, in photo: CGSize) -> CGRect {
        CGRect(
            x: box.minX / photo.width, y: 1 - box.maxY / photo.height,
            width: box.width / photo.width, height: box.height / photo.height
        )
    }

    private func pixelBox(_ box: CGRect, in photo: CGSize) -> CGRect {
        CGRect(
            x: box.minX * photo.width, y: (1 - box.maxY) * photo.height,
            width: box.width * photo.width, height: box.height * photo.height
        )
    }

    /// `outline` is the size of the card's own outline, or nil when its corners weren't found.
    private func crop(box: CGRect, from photo: TurnedPhoto) -> (image: UIImage, outline: CGSize?)? {
        let cgImage = photo.image
        let visionBox = visionBox(box, in: photo.size)
        if let match = steadyCorners(near: visionBox, in: cgImage, photo: photo.size),
           let image = cropCard(from: cgImage, observation: match) {
            return (image, sides(of: match, photo: photo.size))
        }
        // A card that the photo's edge cuts off is as short as an angled one.
        if photo.isInsidePhoto(box), let match = angledCorners(near: visionBox, in: cgImage),
           let image = cropCard(from: cgImage, observation: match) {
            // Its size doesn't show whether the card is whole, as it looks shorter than it is.
            return (image, nil)
        }
        return axisAlignedVisionCrop(from: cgImage, visionBox: visionBox).map { ($0, nil) }
    }

    private func angledCorners(near box: CGRect, in cgImage: CGImage) -> VNRectangleObservation? {
        let region = cornerRegion(around: box)
        let regions = ([0] + Self.outlineSearchSteps).map { step in
            region.insetBy(dx: -region.width * step, dy: -region.height * step)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        }.filter { !$0.isEmpty }
        return angledCorners(near: box, in: cgImage, regions: regions, minimumMatch: Self.minimumCropMatch)
    }

    /// The card's real corners, so that tilted cards are straightened.
    private func steadyCorners(near box: CGRect, in cgImage: CGImage, photo: CGSize) -> VNRectangleObservation? {
        steadyOutline(in: cornerRegion(around: box), of: cgImage) {
            bestCorners(among: $0, near: box, photo: photo, minimumMatch: Self.minimumCropMatch)
        }
    }

    /// One quick search, for judging a box.
    private func corners(near box: CGRect, in cgImage: CGImage, photo: CGSize) -> VNRectangleObservation? {
        outline(in: cornerRegion(around: box), of: cgImage) { bestCorners(among: $0, near: box, photo: photo) }
    }

    private func cornerRegion(around box: CGRect) -> CGRect {
        box.insetBy(dx: -box.width * Self.cornerSearchMargin, dy: -box.height * Self.cornerSearchMargin)
    }

    private func bestCorners(
        among quads: [VNRectangleObservation], near box: CGRect, photo: CGSize,
        minimumMatch: CGFloat = minimumCornerMatch
    ) -> VNRectangleObservation? {
        quads.filter { isCardShaped($0, photo: photo) }
            .map { (observation: $0, match: RectangleFilter.iou($0.boundingBox, box)) }
            .filter { $0.match >= minimumMatch }
            .max { $0.match < $1.match }?
            .observation
    }

    private func isCardShaped(
        _ observation: VNRectangleObservation, photo: CGSize, tolerance: CGFloat = shapeTolerance
    ) -> Bool {
        let sides = sides(of: observation, photo: photo)
        guard sides.width > 0, sides.height > 0 else { return false }
        let target = RectangleFilter.targetAspectRatio
        return abs(min(sides.width, sides.height) / max(sides.width, sides.height) - target)
            <= target * tolerance
    }

    /// The outline's average width and height in pixels.
    private func sides(of observation: VNRectangleObservation, photo: CGSize) -> CGSize {
        func side(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot((a.x - b.x) * photo.width, (a.y - b.y) * photo.height)
        }
        let width = side(observation.topLeft, observation.topRight)
            + side(observation.bottomLeft, observation.bottomRight)
        let height = side(observation.topLeft, observation.bottomLeft)
            + side(observation.topRight, observation.bottomRight)
        return CGSize(width: width / 2, height: height / 2)
    }
}
