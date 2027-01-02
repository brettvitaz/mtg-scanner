import CoreGraphics
import Vision

extension CardCropService {
    /// Degrees that a corner may differ from a right angle when a card is seen from the side.
    private static let angledCornerTolerance: Float = 30
    /// How closely two searches must agree on a card's outline.
    private static let angledAgreement: CGFloat = 0.95

    /// The corners of a card seen from so far to the side that its outline no longer has a card's shape.
    /// A wrong outline cuts off a part of the card, so two searches must agree on it.
    func angledCorners(
        near box: CGRect, in cgImage: CGImage, regions: [CGRect], minimumMatch: CGFloat
    ) -> VNRectangleObservation? {
        let photo = CGSize(width: cgImage.width, height: cgImage.height)
        let outlines = regions.compactMap { region in
            runRectangleDetection(
                in: cgImage, regionOfInterest: region, cornerTolerance: Self.angledCornerTolerance
            )
            .filter { AngledCardShape.isCard($0.corners(in: photo), photo: photo) }
            .map { (outline: $0, match: RectangleFilter.iou($0.boundingBox, box)) }
            .filter { $0.match >= minimumMatch }
            .max { $0.match < $1.match }?.outline
        }
        func agreeing(_ outline: VNRectangleObservation) -> Int {
            outlines.filter {
                RectangleFilter.iou($0.boundingBox, outline.boundingBox) >= Self.angledAgreement
            }.count
        }
        return outlines.filter { agreeing($0) > 1 }.max { agreeing($0) < agreeing($1) }
    }
}

/// Tells whether four corners in a photo can be a card lying at an angle to the camera.
enum AngledCardShape {
    /// Focal lengths to try, as a share of the photo's diagonal. A phone's main camera has about 0.6, and a photo cut
    /// to the preview or zoomed in has more.
    private static let focalLengths: [CGFloat] = [0.6, 0.8, 1.1, 1.5]
    private static let shapeTolerance: CGFloat = 0.12
    /// The cosine of the angle between the card's sides, which is 0 for a right angle.
    private static let skewTolerance: CGFloat = 0.1
    /// From about 45 degrees a card looks as wide as tall, and its crop could come out on its side.
    private static let widestOutline: CGFloat = 0.95

    /// `corners` go around the card from the top left, in pixels from the photo's center.
    static func isCard(_ corners: [CGPoint], photo: CGSize) -> Bool {
        guard corners.count == 4 else { return false }
        let outline = outlineSize(corners)
        let isTall = outline.height > outline.width
        guard min(outline.width, outline.height) <= widestOutline * max(outline.width, outline.height) else {
            return false
        }
        let diagonal = hypot(photo.width, photo.height)
        return focalLengths.contains { focalLength in
            guard let sides = sides(corners, focalLength: focalLength * diagonal) else { return false }
            let short = (isTall ? sides.across : sides.down).length, long = (isTall ? sides.down : sides.across).length
            guard short > 0, long > 0 else { return false }
            return abs(short / long / RectangleFilter.targetAspectRatio - 1) <= shapeTolerance
                && abs(sides.across.dot(sides.down)) / (short * long) <= skewTolerance
        }
    }

    private static func outlineSize(_ corners: [CGPoint]) -> CGSize {
        func length(_ one: Int, _ other: Int) -> CGFloat {
            hypot(corners[one].x - corners[other].x, corners[one].y - corners[other].y)
        }
        return CGSize(width: (length(0, 1) + length(3, 2)) / 2, height: (length(0, 3) + length(1, 2)) / 2)
    }

    /// The card's sides as they lie in space, up to a common scale. A rectangle's corners fix them once the focal
    /// length is known.
    private static func sides(_ corners: [CGPoint], focalLength: CGFloat) -> (across: Vector, down: Vector)? {
        let rays = corners.map { Vector(x: $0.x / focalLength, y: $0.y / focalLength, z: 1) }
        let (topLeft, topRight, bottomRight, bottomLeft) = (rays[0], rays[1], rays[2], rays[3])
        let diagonal = topLeft.cross(bottomRight)
        let right = topRight.cross(bottomRight).dot(bottomLeft), left = bottomLeft.cross(bottomRight).dot(topRight)
        guard right != 0, left != 0 else { return nil }
        return (
            topRight.scaled(diagonal.dot(bottomLeft) / right).minus(topLeft),
            bottomLeft.scaled(diagonal.dot(topRight) / left).minus(topLeft)
        )
    }

    private struct Vector {
        let x, y, z: CGFloat

        var length: CGFloat { dot(self).squareRoot() }

        func dot(_ other: Vector) -> CGFloat { x * other.x + y * other.y + z * other.z }

        func cross(_ other: Vector) -> Vector {
            Vector(x: y * other.z - z * other.y, y: z * other.x - x * other.z, z: x * other.y - y * other.x)
        }

        func scaled(_ factor: CGFloat) -> Vector { Vector(x: x * factor, y: y * factor, z: z * factor) }

        func minus(_ other: Vector) -> Vector { Vector(x: x - other.x, y: y - other.y, z: z - other.z) }
    }
}

private extension VNRectangleObservation {
    /// Pixels from the photo's center, going around from the top left.
    func corners(in photo: CGSize) -> [CGPoint] {
        [topLeft, topRight, bottomRight, bottomLeft].map {
            CGPoint(x: ($0.x - 0.5) * photo.width, y: (0.5 - $0.y) * photo.height)
        }
    }
}
