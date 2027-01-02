import CoreGraphics
import UIKit

/// A photo turned clockwise by some angle, with a way back to the original's coordinates.
///
/// The card model finds upright cards best, so tilted and sideways pages are searched turned.
/// Coordinates are pixels with a top-left origin.
struct TurnedPhoto {
    let image: CGImage
    let size: CGSize
    let photoSize: CGSize
    let degrees: CGFloat
    private let toPhoto: CGAffineTransform

    /// `scale` shrinks the picture; nil when it can't be drawn.
    init?(_ photo: CGImage, degrees: CGFloat, scale: CGFloat = 1) {
        let full = CGSize(width: photo.width, height: photo.height)
        photoSize = full
        self.degrees = degrees
        guard degrees != 0 || scale != 1 else {
            image = photo
            size = full
            toPhoto = .identity
            return
        }
        let turn = CGAffineTransform(translationX: -full.width / 2, y: -full.height / 2)
            .concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let bounds = CGRect(origin: .zero, size: full).applying(turn)
        let canvas = CGSize(width: bounds.width.rounded(), height: bounds.height.rounded())
        let transform = turn.concatenating(CGAffineTransform(translationX: canvas.width / 2, y: canvas.height / 2))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let drawn = UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            context.cgContext.concatenate(transform)
            UIImage(cgImage: photo).draw(in: CGRect(origin: .zero, size: full))
        }
        guard let drawnImage = drawn.cgImage else { return nil }
        image = drawnImage
        size = canvas
        toPhoto = transform.inverted()
    }

    /// The original photo's short side at this picture's scale.
    var shortSide: CGFloat { min(photoSize.width, photoSize.height) / hypot(toPhoto.a, toPhoto.b) }

    /// The same rectangle in a picture turned by the same angle at another scale.
    func convert(_ rect: CGRect, to other: TurnedPhoto) -> CGRect {
        let scale = other.size.width / size.width
        return rect.applying(CGAffineTransform(scaleX: scale, y: scale))
    }

    func photoPoint(_ point: CGPoint) -> CGPoint { point.applying(toPhoto) }

    func turnedPoint(_ point: CGPoint) -> CGPoint { point.applying(toPhoto.inverted()) }

    /// The upright rectangle that encloses `rect` in the original photo.
    func photoRect(_ rect: CGRect) -> CGRect { rect.applying(toPhoto) }

    func turnedRect(_ rect: CGRect) -> CGRect { rect.applying(toPhoto.inverted()) }

    /// The rectangle's area in the original photo.
    func photoArea(_ rect: CGRect) -> CGFloat {
        rect.width * rect.height * abs(toPhoto.a * toPhoto.d - toPhoto.b * toPhoto.c)
    }

    /// The same size in the original photo's pixels.
    func photoSize(_ size: CGSize) -> CGSize {
        let scale = hypot(toPhoto.a, toPhoto.b)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// False when the rectangle reaches the original photo's edge, so the card may be cut off.
    func isInsidePhoto(_ rect: CGRect) -> Bool {
        let margin = min(photoSize.width, photoSize.height) * 0.01
        let inner = CGRect(origin: .zero, size: photoSize).insetBy(dx: margin, dy: margin)
        return [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)
        ].allSatisfy { inner.contains(photoPoint($0)) }
    }
}

extension CGPoint {
    func isInside(_ size: CGSize) -> Bool { CGRect(origin: .zero, size: size).contains(self) }
}

/// A box in a turned photo, placed in the original. Its sides are upright when the photo is turned by `degrees`.
struct TurnedBox {
    let center: CGPoint
    let size: CGSize
    let degrees: CGFloat

    /// True when `other`, from another view, shows as much of the card. Whole cards covered at least 97% of a box in
    /// which they leaned. Cards that really were cut off covered at most 91%, by a box around only the name and the art.
    func isCovered(by other: TurnedBox) -> Bool { share(coveredBy: other) >= 0.95 }

    private var area: CGFloat { size.width * size.height }
    private var rect: CGRect {
        CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
    }

    /// The share of this box inside the smallest box, turned the same way, that holds `other`.
    func share(coveredBy other: TurnedBox) -> CGFloat {
        let offset = CGPoint(x: other.center.x - center.x, y: other.center.y - center.y)
            .applying(CGAffineTransform(rotationAngle: degrees * .pi / 180))
        let covered = other.rect
            .applying(CGAffineTransform(rotationAngle: (degrees - other.degrees) * .pi / 180))
            .offsetBy(dx: offset.x, dy: offset.y)
            .intersection(rect)
        return covered.isNull ? 0 : covered.width * covered.height / area
    }
}
