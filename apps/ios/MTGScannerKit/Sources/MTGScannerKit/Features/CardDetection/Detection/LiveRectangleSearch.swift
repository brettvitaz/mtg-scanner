import CoreGraphics
import CoreVideo
import Vision

/// Finds card outlines in live camera frames, including the small cards of a whole binder page.
///
/// Vision shrinks a frame before it searches, so it misses small cards in the whole picture. Each frame
/// therefore also gets a closer look at one part of the picture. The parts take turns, which keeps the
/// preview fast, and each part's cards stay until its next turn.
struct LiveRectangleSearch {
    /// A card outline, and the time of the frame that showed it there.
    struct Find {
        let observation: VNRectangleObservation
        let seenAt: TimeInterval
    }

    /// Overlapping parts of the picture. A straight card fits completely in at least one of them, also in the middle,
    /// if it covers up to 0.4 of the picture's shorter side and 0.2 of its longer side.
    static let parts = [0, 0.4].flatMap { x in
        [0, 0.2, 0.4].map { y in CGRect(x: x, y: y, width: 0.6, height: 0.6) }
    }

    /// The shortest card side to look for, as a share of the searched area's shorter side.
    private static let minimumSizeInPicture: Float = 0.2
    private static let minimumSizeInPart: Float = 0.15
    /// Parts show more small shapes that aren't cards, so their finds must be surer.
    private static let minimumConfidenceInPart: Float = 0.7
    private static let maximumObservations = 10
    /// Degrees that a corner may differ from a right angle. Steeply seen cards need the larger limit, but many wrong
    /// outlines pass it too. So beyond the smaller one, the outline must be a card's shape in perspective.
    private static let cornerTolerance: CGFloat = 15
    private static let steepCornerTolerance: Float = 30

    private var latest: [[Find]] = Array(repeating: [], count: parts.count)
    private var nextPart = 0

    /// Everything this frame shows, and what other parts showed when it was their turn.
    mutating func finds(
        in pixelBuffer: CVPixelBuffer, at timestamp: TimeInterval, isLandscape: Bool, modelCards: [CGRect] = []
    ) -> [Find] {
        let picture = Self.request(
            minimumSize: Self.minimumSizeInPicture, minimumConfidence: RectangleFilter.minConfidence)
        let part = Self.request(
            minimumSize: Self.minimumSizeInPart, minimumConfidence: Self.minimumConfidenceInPart)
        part.regionOfInterest = Self.parts[nextPart]

        // No orientation hint — pass native landscape buffer so Vision returns corners
        // in native sensor coordinates, matching layerPointConverted's expected input space.
        // Vision detects cards of any aspect ratio within the specified range regardless of
        // whether the card is portrait or landscape relative to the sensor, so no hint is needed
        // to support landscape device orientation.
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        try? handler.perform([picture, part])

        let inPart = (part.results ?? []).filter(Self.canBeCard)
        let current = (picture.results ?? []).filter(Self.canBeCard) + inPart
        latest[nextPart] = []
        let earlier = updateEarlierFinds(
            with: RectangleFilter().filter(current, isLandscape: isLandscape, modelCards: modelCards), at: timestamp)
        latest[nextPart] = inPart.map { Find(observation: $0, seenAt: timestamp) }
        nextPart = (nextPart + 1) % Self.parts.count
        return current.map { Find(observation: $0, seenAt: timestamp) } + earlier
    }

    /// Moves remembered cards to where this frame shows them, so that their old places never come back.
    /// Returns the ones that this frame doesn't show.
    private mutating func updateEarlierFinds(
        with cards: [VNRectangleObservation], at timestamp: TimeInterval
    ) -> [Find] {
        var earlier: [Find] = []
        for part in latest.indices {
            latest[part] = latest[part].map { old in
                let newer = cards.first {
                    RectangleFilter.iou($0.boundingBox, old.observation.boundingBox) > RectangleFilter.iouThreshold
                }
                if let newer { return Find(observation: newer, seenAt: timestamp) }
                earlier.append(old)
                return old
            }
        }
        return earlier
    }

    static func canBeCard(_ outline: VNRectangleObservation) -> Bool {
        let corners = outline.corners(in: RectangleFilter.frameSize)
        let largestError = corners.indices.map { index in
            let corner = corners[index], before = corners[(index + 3) % 4], after = corners[(index + 1) % 4]
            let angle = atan2(before.y - corner.y, before.x - corner.x) - atan2(after.y - corner.y, after.x - corner.x)
            return abs(abs(angle.remainder(dividingBy: 2 * .pi)) - .pi / 2) * 180 / .pi
        }.max() ?? 0
        return largestError <= cornerTolerance || AngledCardShape.isCard(corners, photo: RectangleFilter.frameSize)
    }

    private static func request(minimumSize: Float, minimumConfidence: Float) -> VNDetectRectanglesRequest {
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = maximumObservations
        request.minimumConfidence = minimumConfidence
        request.minimumAspectRatio = RectangleFilter.visionMinAspectRatio
        request.maximumAspectRatio = RectangleFilter.visionMaxAspectRatio
        request.quadratureTolerance = steepCornerTolerance
        request.minimumSize = minimumSize
        return request
    }
}
