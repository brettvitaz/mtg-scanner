import CoreGraphics
import Vision

/// Filters and deduplicates `VNRectangleObservation` results for MTG card detection.
///
/// Responsibilities:
/// - Accept observations whose aspect ratio matches a standard MTG card (63mm × 88mm ≈ 0.716).
/// - Suppress overlapping detections using IoU-based Non-Maximum Suppression (NMS).
/// - Resolve nested rectangles differently for live scan detection and still-image crop generation.
/// - Re-sort accepted observations in reading order (top-left to bottom-right).
struct RectangleFilter {

    // MARK: - Constants

    /// Standard MTG card portrait aspect ratio (short side / long side = 63 / 88 ≈ 0.714).
    static let targetAspectRatio: CGFloat = 63.0 / 88.0

    /// Relative tolerance used by the stricter crop-generation path.
    static let cropAspectRatioTolerance: CGFloat = 0.20

    /// Relative tolerance used by live scan mode where perspective distortion is more common.
    static let scanAspectRatioTolerance: CGFloat = 0.30
    /// Live scan mode measures the sides in pixels, so that the limits are the same however far a card is turned.
    /// The sides that run most nearly up the phone are the height. A phone that leans back sees a card shortened,
    /// at the limit wider than high.
    static let scanWidthsPerHeight: ClosedRange<CGFloat> = 0.604...1.2
    /// A card's art lies across the card and has a card's shape too. So an outline that lies across the phone only
    /// counts with a sign that it is a card: the card model sees one in the same place, or the outline has art or a
    /// text box inside. Otherwise it may be turned by this much from upright, in radians. The model misses many cards
    /// that lie askew, and the art of a card that is turned less is left out once Vision finds the card's edge.
    static let largestTurnWithoutSign: CGFloat = 72 * .pi / 180
    static let scanWidthsPerHeightAcross: ClosedRange<CGFloat> = (1 / 0.86)...(1 / 0.57)
    static let overlapWithModelCard: CGFloat = 0.6
    /// Art and text boxes cover at least this much of a card's box. Cards of a page cover less of the page.
    static let smallestPartOfModelCard: CGFloat = 0.2
    /// The art of a card that stands up is refused for lying across the phone. So an outline that passes can only be
    /// art if the card's box is at least this wide for its height. A narrower box may be a page around a card.
    static let narrowestBoxAroundArt: CGFloat = 0.9

    /// The camera buffer is 1920×1080 (16:9) per CameraSessionManager's `.hd1920x1080` preset.
    /// In Vision normalized coordinates (0–1), 1 unit in x = 1920 pixels but 1 unit in y = only
    /// 1080 pixels. x-distances are therefore compressed by 9/16 relative to y-distances.
    ///
    /// When the device is in portrait, a card standing upright has its long axis horizontal in
    /// the sensor, yielding an observed normalized ratio ≈ 0.785 (accepted by the standard band).
    ///
    /// When the device is in landscape, a card standing upright has its long axis vertical in the
    /// sensor, yielding:
    ///   norm_width = 63k/1920,  norm_height = 88k/1080
    ///   ratio = (63/88) × (1080/1920) ≈ 0.402
    ///
    /// `portraitInBufferRatio` is the center of the second band used only in landscape mode.
    /// Only ONE band is active at a time (chosen by `isLandscape`) to keep false positives low.
    ///
    /// Both bands only fit cards that lie straight. Live scan mode uses `scanWidthsPerHeight` instead.
    static let portraitInBufferRatio: CGFloat = targetAspectRatio * (1080.0 / 1920.0)

    /// Minimum Vision confidence required to consider an observation.
    static let minConfidence: Float = 0.4

    /// Minimum aspect ratio for VNDetectRectanglesRequest.
    /// Vision uses bounding-box width/height which can be distorted for rotated cards,
    /// so these are wider than the edge-based filter to avoid premature rejection.
    static let visionMinAspectRatio: Float = 0.30

    /// Maximum aspect ratio for VNDetectRectanglesRequest.
    /// Reciprocal of visionMinAspectRatio to cover cards rotated in both directions.
    static let visionMaxAspectRatio: Float = Float(1.0 / Double(visionMinAspectRatio))

    /// IoU threshold above which two observations are treated as duplicates.
    static let iouThreshold: CGFloat = 0.45

    /// Minimum fraction of the smaller box that must be covered by the larger box to count as
    /// a contained false positive.
    static let containmentThreshold: CGFloat = 0.90

    /// Minimum larger/smaller area ratio required before containment suppression fires.
    static let containmentAreaRatioThreshold: CGFloat = 1.50

    /// A card's art covers about 0.37 of it. Two cards side by side also look like one turned card, but each
    /// covers nearly half of it.
    static let largestPartOfCard: CGFloat = 0.42
    /// How much smaller one card of a pair may look, and how much their boxes may overlap. A text box has about 0.7 of
    /// the art's size.
    static let smallestShareInPair: CGFloat = 0.85
    static let overlapInPair: CGFloat = 0.1
    /// One of two cards side by side fills its half of the outline around both: it covers this much of the long and
    /// the short side, and starts this close to the end. Vision often draws it narrower, but the art and name of a
    /// single card then look the same, so such a find says nothing.
    static let lengthOfHalf: ClosedRange<CGFloat> = 0.4...0.55
    static let smallestSpanOfHalf: CGFloat = 0.85
    static let largestGapBesideHalf: CGFloat = 0.065
    /// The text box of one of the two cards covers at least this much of the outline, and of its long side.
    static let smallestPartOfPair: CGFloat = 0.115
    static let shortestPartOfPair: CGFloat = 0.36
    /// Art and text boxes span most of a card's short side. Cards on a mat or a page span less of it.
    static let partSpan: CGFloat = 0.7
    static let frameSize = CGSize(width: 1920, height: 1080)
    static let bufferAspectRatio = frameSize.width / frameSize.height

    static let hintedCropMinAreaRatio: CGFloat = 0.60
    static let hintedCropMinHintCoverage: CGFloat = 0.45
    static let hintedCropMinCandidateCoverage: CGFloat = 0.50

    struct Configuration {
        let aspectRatioTolerance: CGFloat
        let enablesContainmentSuppression: Bool
        let prefersContainedSingleCard: Bool
        /// Live frames always have the same shape, so their outlines can be measured in pixels.
        let measuresInPixels: Bool

        static let scan = Configuration(
            aspectRatioTolerance: RectangleFilter.scanAspectRatioTolerance,
            enablesContainmentSuppression: true,
            prefersContainedSingleCard: false,
            measuresInPixels: true
        )
        static let crop = Configuration(
            aspectRatioTolerance: RectangleFilter.cropAspectRatioTolerance,
            enablesContainmentSuppression: true,
            prefersContainedSingleCard: true,
            measuresInPixels: false
        )
    }

    let configuration: Configuration

    init(configuration: Configuration = .scan) {
        self.configuration = configuration
    }

    // MARK: - Public API

    /// Returns filtered, deduplicated, and sorted observations from the given array.
    ///
    /// `isLandscape` says how the phone is held, and so which way a card standing upright for the user lies in the
    /// frame. `modelCards` are the places where the card model last saw cards, which
    /// helps scan mode with cards that lie across the phone.
    ///
    /// Steps:
    /// 1. Drops observations below `minConfidence`.
    /// 2. Drops observations that don't have a card's shape.
    /// 3. Applies IoU-based NMS (higher-confidence observation wins ties).
    /// 4. Suppresses nested boxes. Scan mode prefers enclosing single-card candidates; crop mode
    ///    prefers contained single-card candidates to avoid bin/table edges winning crop selection.
    /// 5. Re-sorts in top-left → bottom-right reading order.
    func filter(
        _ observations: [VNRectangleObservation], isLandscape: Bool, modelCards: [CGRect] = []
    ) -> [VNRectangleObservation] {
        filterResult(observations, isLandscape: isLandscape, modelCards: modelCards).observations
    }

    func filterResult(
        _ observations: [VNRectangleObservation], isLandscape: Bool, modelCards: [CGRect] = []
    ) -> FilterResult {
        let candidates = droppingPartsOfModelCards(
            droppingPartsOfCards(observations), modelCards: modelCards, isLandscape: isLandscape)
        let result = rankedResult(
            configuration.measuresInPixels ? candidates.filter {
                isLiveCard($0, isLandscape: isLandscape, modelCards: modelCards, among: observations)
            } : candidates,
            isLandscape: isLandscape,
            visionHint: nil,
            preferSingle: false
        )
        return FilterResult(
            observations: result.observations,
            containmentSuppressionCount: result.containmentSuppressionCount,
            needsCardModel: observations.contains {
                $0.confidence >= Self.minConfidence
                    && (isUprightCard($0, isLandscape: isLandscape) || liesAcross($0, isLandscape: isLandscape))
            }
        )
    }

    /// Returns accepted observations ranked for still-image crop generation.
    ///
    /// `visionHint` is an optional normalized rectangle in Vision coordinates
    /// (bottom-left origin). When present, it biases ranking toward the rectangle
    /// that best overlaps the detector box without making the detector box the crop.
    func rank(
        _ observations: [VNRectangleObservation],
        isLandscape: Bool,
        visionHint: CGRect?,
        preferSingle: Bool
    ) -> [VNRectangleObservation] {
        rankedResult(
            observations,
            isLandscape: isLandscape,
            visionHint: visionHint,
            preferSingle: preferSingle
        ).observations
    }

    private func rankedResult(
        _ observations: [VNRectangleObservation],
        isLandscape: Bool,
        visionHint: CGRect?,
        preferSingle: Bool
    ) -> RankedResult {
        let candidates = observations
            .filter { $0.confidence >= Self.minConfidence }
            .filter { configuration.measuresInPixels || isCardAspectRatio($0, isLandscape: isLandscape) }
            .filter { isHintEligible($0, visionHint: visionHint, preferSingle: preferSingle) }
            .sorted {
                score($0, isLandscape: isLandscape, visionHint: visionHint) >
                    score($1, isLandscape: isLandscape, visionHint: visionHint)
            }

        let nmsAccepted = applyNMS(to: candidates)
        let containedSuppression = applyContainmentSuppression(to: nmsAccepted)
        var accepted = containedSuppression.observations

        if preferSingle {
            accepted.sort {
                score($0, isLandscape: isLandscape, visionHint: visionHint) >
                    score($1, isLandscape: isLandscape, visionHint: visionHint)
            }
            if visionHint == nil {
                accepted = Array(accepted.prefix(1))
            }
        } else {
            accepted.sort(by: Self.readingOrder)
        }

        return RankedResult(
            observations: accepted,
            containmentSuppressionCount: containedSuppression.suppressionCount
        )
    }
}

private extension RectangleFilter {
    /// The art and text box of a card have a card's shape, and the card itself can fail the shape check, for
    /// example when it lies across the phone. So its parts have to go before that.
    func droppingPartsOfCards(_ observations: [VNRectangleObservation]) -> [VNRectangleObservation] {
        let cards = observations.filter { $0.confidence >= Self.minConfidence && hasCardShapeInPixels($0) }
        let parts = Set(cards.flatMap { Self.parts(of: $0, among: observations) }.map(ObjectIdentifier.init))
        return observations.filter { !parts.contains(ObjectIdentifier($0)) }
    }

    /// The same when Vision misses the card's own edge, but the card model sees the card.
    func droppingPartsOfModelCards(
        _ observations: [VNRectangleObservation], modelCards: [CGRect], isLandscape: Bool
    ) -> [VNRectangleObservation] {
        let parts = Set(modelCards.flatMap { card -> [VNRectangleObservation] in
            let width = card.width * Self.bufferAspectRatio
            let widthPerHeight = isLandscape ? width / card.height : card.height / width
            guard widthPerHeight >= Self.narrowestBoxAroundArt else { return [] }
            return Self.withoutPairs(observations.filter {
                Self.area(of: $0.boundingBox) >= Self.area(of: card) * Self.smallestPartOfModelCard
                    && Self.isSmallAndInside($0.boundingBox, card)
            })
        }.map(ObjectIdentifier.init))
        return observations.filter { !parts.contains(ObjectIdentifier($0)) }
    }

    /// A row of three cards (0.47) is no card (0.72). A steeply seen card can look nearly square.
    func hasCardShapeInPixels(_ observation: VNRectangleObservation) -> Bool {
        guard let ratio = Self.ratioInPixels(of: observation) else { return false }
        return abs(ratio / Self.targetAspectRatio - 1) <= Self.cropAspectRatioTolerance
            || AngledCardShape.isCard(observation.corners(in: Self.frameSize), photo: Self.frameSize)
    }

    /// The art and text box inside an outline.
    static func parts(
        of card: VNRectangleObservation, among observations: [VNRectangleObservation]
    ) -> [VNRectangleObservation] {
        withoutPairs(observations.filter {
            isSmallAndInside($0.boundingBox, card.boundingBox) && !isHalf($0, of: card)
                && extent(of: $0, in: card).short.length >= partSpan
        })
    }

    private static func isHalf(
        _ part: VNRectangleObservation, of outline: VNRectangleObservation, minimumSpan: CGFloat = smallestSpanOfHalf
    ) -> Bool {
        guard containmentRatio(of: part.boundingBox, in: outline.boundingBox) >= containmentThreshold
        else { return false }
        let (long, short) = extent(of: part, in: outline)
        return lengthOfHalf.contains(long.length) && short.length >= minimumSpan
            && min(long.lowerBound, 1 - long.upperBound) <= largestGapBesideHalf
    }

    /// Art and text boxes lie across their own card. One that lies along the outline and in one half of it belongs to
    /// one of two cards side by side.
    private static func liesAlongHalf(_ part: VNRectangleObservation, of outline: VNRectangleObservation) -> Bool {
        guard containmentRatio(of: part.boundingBox, in: outline.boundingBox) >= containmentThreshold
        else { return false }
        let (long, short) = extent(of: part, in: outline)
        return long.length >= shortestPartOfPair && long.length * short.length >= smallestPartOfPair
            && isParallel(part, to: outline)
            && (long.upperBound <= lengthOfHalf.upperBound || long.lowerBound >= 1 - lengthOfHalf.upperBound)
    }

    private static func withoutPairs(_ parts: [VNRectangleObservation]) -> [VNRectangleObservation] {
        parts.filter { part in !parts.contains { areAPair($0.boundingBox, part.boundingBox) } }
    }

    private static func isSmallAndInside(_ part: CGRect, _ card: CGRect) -> Bool {
        area(of: part) <= area(of: card) * largestPartOfCard
            && containmentRatio(of: part, in: card) >= containmentThreshold
    }

    /// Two cards side by side, which together look like one turned card. A card's art and text box differ more in size.
    static func areAPair(_ one: CGRect, _ other: CGRect) -> Bool {
        let areas = [area(of: one), area(of: other)].sorted()
        return areas[0] >= areas[1] * smallestShareInPair && iou(one, other) < overlapInPair
    }

    private func applyNMS(to candidates: [VNRectangleObservation]) -> [VNRectangleObservation] {
        var accepted: [VNRectangleObservation] = []
        for obs in candidates {
            let isDuplicate = accepted.contains { Self.iou(obs.boundingBox, $0.boundingBox) > Self.iouThreshold }
            if !isDuplicate {
                accepted.append(obs)
            }
        }
        return accepted
    }

    private func applyContainmentSuppression(
        to observations: [VNRectangleObservation]
    ) -> ContainmentSuppressionResult {
        guard configuration.enablesContainmentSuppression else {
            return ContainmentSuppressionResult(observations: observations, suppressionCount: 0)
        }
        return suppressContainedObservations(observations)
    }

    // MARK: - Helpers

    static func readingOrder(_ a: VNRectangleObservation, _ b: VNRectangleObservation) -> Bool {
        let ay = a.boundingBox.maxY
        let by = b.boundingBox.maxY
        if abs(ay - by) > 0.05 { return ay > by }
        return a.boundingBox.minX < b.boundingBox.minX
    }

    private func score(_ obs: VNRectangleObservation, isLandscape: Bool, visionHint: CGRect?) -> CGFloat {
        let confidenceScore = CGFloat(obs.confidence)
        let aspectScore = aspectCloseness(obs, isLandscape: isLandscape)
        let areaScore = min(1, Self.area(of: obs.boundingBox) / 0.35)
        let hintScore = visionHint.map { hintSupportScore(obs.boundingBox, hint: $0) } ?? 0
        let hintWeight: CGFloat = visionHint == nil ? 0 : 0.35
        let baseWeight: CGFloat = 1 - hintWeight
        let areaWeight: CGFloat = configuration.prefersContainedSingleCard ? 0.03 : 0.10
        let confidenceWeight = 0.65 - areaWeight

        return baseWeight * (confidenceScore * confidenceWeight + aspectScore * 0.35 + areaScore * areaWeight)
            + hintScore * hintWeight
    }

    private func aspectCloseness(_ obs: VNRectangleObservation, isLandscape: Bool) -> CGFloat {
        guard let ratio = configuration.measuresInPixels ? Self.ratioInPixels(of: obs) : edgeAspectRatio(obs)
        else { return 0 }
        let isSquashed = isLandscape && !configuration.measuresInPixels
        let center = isSquashed ? Self.portraitInBufferRatio : Self.targetAspectRatio
        let relativeError = abs(ratio - center) / center
        return max(0, 1 - relativeError / configuration.aspectRatioTolerance)
    }

    private func isLiveCard(
        _ obs: VNRectangleObservation, isLandscape: Bool, modelCards: [CGRect], among all: [VNRectangleObservation]
    ) -> Bool {
        if isUprightCard(obs, isLandscape: isLandscape) { return true }
        guard liesAcross(obs, isLandscape: isLandscape) else { return false }
        // Two cards side by side have a card's shape too.
        guard !all.contains(where: { Self.isHalf($0, of: obs) || Self.liesAlongHalf($0, of: obs) }) else {
            return false
        }
        return modelCards.contains { Self.iou($0, obs.boundingBox) >= Self.overlapWithModelCard }
            || Self.turnOfLongSide(of: obs, isLandscape: isLandscape) <= Self.largestTurnWithoutSign
            || Self.parts(of: obs, among: all).contains { !Self.isHalf($0, of: obs, minimumSpan: Self.partSpan) }
    }

    private func isUprightCard(_ obs: VNRectangleObservation, isLandscape: Bool) -> Bool {
        Self.widthPerHeight(of: obs, isLandscape: isLandscape).map(Self.scanWidthsPerHeight.contains) ?? false
    }

    private func liesAcross(_ obs: VNRectangleObservation, isLandscape: Bool) -> Bool {
        Self.widthPerHeight(of: obs, isLandscape: isLandscape).map(Self.scanWidthsPerHeightAcross.contains) ?? false
    }

    private func isCardAspectRatio(_ obs: VNRectangleObservation, isLandscape: Bool) -> Bool {
        guard let ratio = edgeAspectRatio(obs) else { return false }
        let center = isLandscape ? Self.portraitInBufferRatio : Self.targetAspectRatio
        let lower = center * (1 - configuration.aspectRatioTolerance)
        let upper = center * (1 + configuration.aspectRatioTolerance)
        return ratio >= lower && ratio <= upper
    }

    private func edgeAspectRatio(_ obs: VNRectangleObservation) -> CGFloat? {
        func length(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        let topEdge = length(obs.topLeft, obs.topRight)
        let bottomEdge = length(obs.bottomLeft, obs.bottomRight)
        let leftEdge = length(obs.topLeft, obs.bottomLeft)
        let rightEdge = length(obs.topRight, obs.bottomRight)

        let avgWidth = (topEdge + bottomEdge) / 2
        let avgHeight = (leftEdge + rightEdge) / 2
        guard avgWidth > 0, avgHeight > 0 else { return nil }

        return min(avgWidth, avgHeight) / max(avgWidth, avgHeight)
    }

    private func hintSupportScore(_ rect: CGRect, hint: CGRect) -> CGFloat {
        let intersection = rect.intersection(hint)
        guard !intersection.isNull else { return 0 }
        let supportArea = Self.area(of: intersection)
        let largerArea = max(Self.area(of: rect), Self.area(of: hint))
        guard largerArea > 0 else { return 0 }
        return supportArea / largerArea
    }

    private func isHintEligible(
        _ obs: VNRectangleObservation,
        visionHint: CGRect?,
        preferSingle: Bool
    ) -> Bool {
        guard preferSingle, let visionHint else { return true }
        let rect = obs.boundingBox
        let rectArea = Self.area(of: rect)
        let hintArea = Self.area(of: visionHint)
        guard rectArea > 0, hintArea > 0 else { return false }

        let intersection = rect.intersection(visionHint)
        guard !intersection.isNull else { return false }
        let intersectionArea = Self.area(of: intersection)
        let areaRatio = rectArea / hintArea
        let hintCoverage = intersectionArea / hintArea
        let candidateCoverage = intersectionArea / rectArea

        return areaRatio >= Self.hintedCropMinAreaRatio &&
            hintCoverage >= Self.hintedCropMinHintCoverage &&
            candidateCoverage >= Self.hintedCropMinCandidateCoverage
    }

    private func suppressContainedObservations(
        _ observations: [VNRectangleObservation]
    ) -> ContainmentSuppressionResult {
        let containment = containmentGraph(for: observations)
        guard containment.contains(where: { !$0.isEmpty }) else {
            return ContainmentSuppressionResult(observations: observations, suppressionCount: 0)
        }

        let aggregateIndices = Set(observations.indices.filter { index in
            let childCount = directChildren(of: index, in: containment).count
            return configuration.prefersContainedSingleCard ? childCount >= 1 : childCount > 1
        })
        let suppressedIndices = Set(observations.indices.filter { index in
            if aggregateIndices.contains(index) {
                return true
            }

            return observations.indices.contains { ancestor in
                guard ancestor != index else { return false }
                guard !aggregateIndices.contains(ancestor) else { return false }
                return containment[ancestor].contains(index)
            }
        })

        let kept = observations.enumerated().compactMap { index, observation in
            suppressedIndices.contains(index) ? nil : observation
        }

        return ContainmentSuppressionResult(
            observations: kept,
            suppressionCount: suppressedIndices.count
        )
    }

    private func containmentGraph(for observations: [VNRectangleObservation]) -> [Set<Int>] {
        observations.indices.map { outerIndex in
            Set(observations.indices.filter { innerIndex in
                outerIndex != innerIndex
                    && Self.substantiallyContains(
                        observations[outerIndex].boundingBox,
                        observations[innerIndex].boundingBox
                    )
            })
        }
    }

    private func directChildren(of parentIndex: Int, in containment: [Set<Int>]) -> [Int] {
        containment[parentIndex].filter { childIndex in
            !containment[parentIndex].contains { intermediateIndex in
                intermediateIndex != childIndex
                    && containment[intermediateIndex].contains(childIndex)
            }
        }
    }

    private static func substantiallyContains(_ outer: CGRect, _ inner: CGRect) -> Bool {
        let outerArea = area(of: outer)
        let innerArea = area(of: inner)
        guard outerArea > 0, innerArea > 0 else { return false }
        guard outerArea / innerArea >= containmentAreaRatioThreshold else { return false }
        return containmentRatio(of: inner, in: outer) >= containmentThreshold
    }
}

// MARK: - Sides in pixels

/// For live frames, which are 16:9. Vision counts both directions from 0 to 1, which squashes the longer one. A
/// turned card's sides can't be compared that way.
private extension RectangleFilter {
    /// The outline's two directions, each averaged over two opposite sides. The frame's height is 1.
    static func sidesInPixels(of card: VNRectangleObservation) -> (width: CGVector, height: CGVector) {
        func side(_ start: CGPoint, _ end: CGPoint) -> CGVector {
            CGVector(dx: (end.x - start.x) * bufferAspectRatio, dy: end.y - start.y)
        }
        func average(_ one: CGVector, _ other: CGVector) -> CGVector {
            CGVector(dx: (one.dx + other.dx) / 2, dy: (one.dy + other.dy) / 2)
        }
        return (
            average(side(card.topLeft, card.topRight), side(card.bottomLeft, card.bottomRight)),
            average(side(card.bottomLeft, card.topLeft), side(card.bottomRight, card.topRight)))
    }

    static func length(_ side: CGVector) -> CGFloat { hypot(side.dx, side.dy) }

    /// The short side as a share of the long side.
    static func ratioInPixels(of card: VNRectangleObservation) -> CGFloat? {
        let sides = sidesInPixels(of: card)
        let lengths = [length(sides.width), length(sides.height)].sorted()
        return lengths[0] > 0 ? lengths[0] / lengths[1] : nil
    }

    /// The side across the phone as a share of the side that runs up the phone.
    static func widthPerHeight(of card: VNRectangleObservation, isLandscape: Bool) -> CGFloat? {
        // Held upright, the phone's top points along the frame's long side.
        func upness(_ side: CGVector) -> CGFloat {
            let steepness = abs(side.dy) - abs(side.dx)
            return isLandscape ? steepness : -steepness
        }
        let sides = sidesInPixels(of: card)
        let (up, across) = upness(sides.width) > upness(sides.height)
            ? (sides.width, sides.height) : (sides.height, sides.width)
        return length(up) > 0 ? length(across) / length(up) : nil
    }

    /// The angle between the card's long side and the direction that is up for the user, from 0 to a quarter turn.
    static func turnOfLongSide(of card: VNRectangleObservation, isLandscape: Bool) -> CGFloat {
        let sides = sidesInPixels(of: card)
        let long = length(sides.width) > length(sides.height) ? sides.width : sides.height
        let (up, across) = isLandscape ? (long.dy, long.dx) : (long.dx, long.dy)
        return atan2(abs(across), abs(up))
    }

    static func isParallel(_ one: VNRectangleObservation, to other: VNRectangleObservation) -> Bool {
        func longSide(_ outline: VNRectangleObservation) -> CGVector {
            let sides = sidesInPixels(of: outline)
            return length(sides.width) > length(sides.height) ? sides.width : sides.height
        }
        let first = longSide(one), second = longSide(other)
        // The cosine of 45 degrees.
        return abs(first.dx * second.dx + first.dy * second.dy) > length(first) * length(second) * 0.5.squareRoot()
    }

    /// Where the part lies along the card's long and short side, from 0 to 1, also when the card is turned.
    static func extent(
        of part: VNRectangleObservation, in card: VNRectangleObservation
    ) -> (long: ClosedRange<CGFloat>, short: ClosedRange<CGFloat>) {
        func places(of outline: VNRectangleObservation, along side: CGVector) -> ClosedRange<CGFloat> {
            let places = [outline.topLeft, outline.topRight, outline.bottomRight, outline.bottomLeft].map {
                $0.x * bufferAspectRatio * side.dx + $0.y * side.dy
            }
            return (places.min() ?? 0)...(places.max() ?? 0)
        }
        func extent(along side: CGVector) -> ClosedRange<CGFloat> {
            let whole = places(of: card, along: side), covered = places(of: part, along: side)
            guard whole.length > 0 else { return 0...0 }
            let start = (covered.lowerBound - whole.lowerBound) / whole.length
            return start...(start + covered.length / whole.length)
        }
        let sides = sidesInPixels(of: card)
        let isTall = length(sides.height) > length(sides.width)
        return (extent(along: isTall ? sides.height : sides.width), extent(along: isTall ? sides.width : sides.height))
    }
}

extension RectangleFilter {
    static func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let ix = max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
        let iy = max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))
        let intersection = ix * iy
        let union = a.width * a.height + b.width * b.height - intersection
        return union > 0 ? intersection / union : 0
    }

    static func containmentRatio(of inner: CGRect, in outer: CGRect) -> CGFloat {
        let intersection = inner.intersection(outer)
        guard !intersection.isNull else { return 0 }
        let innerArea = area(of: inner)
        guard innerArea > 0 else { return 0 }
        return area(of: intersection) / innerArea
    }

    static func coverage(of rect: CGRect, by coveringRect: CGRect) -> CGFloat {
        let intersection = rect.intersection(coveringRect)
        guard !intersection.isNull else { return 0 }
        let rectArea = area(of: rect)
        guard rectArea > 0 else { return 0 }
        return area(of: intersection) / rectArea
    }

    static func area(of rect: CGRect) -> CGFloat {
        rect.width * rect.height
    }
}

extension RectangleFilter {
    struct FilterResult {
        let observations: [VNRectangleObservation]
        let containmentSuppressionCount: Int
        /// Whether there is an outline that the card model can confirm or rule out.
        let needsCardModel: Bool
    }
}

private extension RectangleFilter {
    struct RankedResult {
        let observations: [VNRectangleObservation]
        let containmentSuppressionCount: Int
    }

    struct ContainmentSuppressionResult {
        let observations: [VNRectangleObservation]
        let suppressionCount: Int
    }
}

private extension ClosedRange<CGFloat> {
    var length: CGFloat { upperBound - lowerBound }
}
