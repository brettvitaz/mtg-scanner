import CoreGraphics
import CoreVideo
import Vision

/// Finds card outlines in live camera frames, including the small cards of a whole binder page.
///
/// Vision shrinks a frame before it searches, so it misses small cards in the whole picture. Each frame
/// therefore also gets a closer look at one part of the picture. The parts take turns, which keeps the
/// preview fast, and each part's cards stay until its next turn.
struct LiveRectangleSearch {
    /// Overlapping corners of the picture. They share 0.2 of each side in the middle. With the phone upright, a card of a
    /// whole page fits completely in at least one of them. With the phone held sideways, such a card is taller than what
    /// the corners share, so the middle row of a page can fit in none.
    static let parts = [0, 0.4].flatMap { x in
        [0, 0.4].map { y in CGRect(x: x, y: y, width: 0.6, height: 0.6) }
    }

    /// The shortest card side to look for, as a share of the searched area's shorter side.
    private static let minimumSizeInPicture: Float = 0.2
    private static let minimumSizeInPart: Float = 0.15
    /// Parts show more small shapes that aren't cards, so their finds must be surer.
    private static let minimumConfidenceInPart: Float = 0.7
    private static let maximumObservations = 10

    private var latest: [[VNRectangleObservation]] = Array(repeating: [], count: parts.count)
    private var nextPart = 0

    mutating func observations(in pixelBuffer: CVPixelBuffer) -> [VNRectangleObservation] {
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

        latest[nextPart] = part.results ?? []
        nextPart = (nextPart + 1) % Self.parts.count
        return (picture.results ?? []) + latest.flatMap { $0 }
    }

    private static func request(minimumSize: Float, minimumConfidence: Float) -> VNDetectRectanglesRequest {
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = maximumObservations
        request.minimumConfidence = minimumConfidence
        request.minimumAspectRatio = RectangleFilter.visionMinAspectRatio
        request.maximumAspectRatio = RectangleFilter.visionMaxAspectRatio
        request.quadratureTolerance = 15.0
        request.minimumSize = minimumSize
        return request
    }
}
