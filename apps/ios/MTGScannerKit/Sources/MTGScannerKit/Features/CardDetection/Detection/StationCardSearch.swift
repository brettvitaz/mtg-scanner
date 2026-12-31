import CoreGraphics

/// Looks for a card both upright and sideways.
///
/// The camera delivers live frames a quarter turn counter-clockwise from upright. The card model
/// misses many borderless cards that way, while some cards are only found sideways.
enum StationCardSearch {
    /// The hole in the scan station's floor can pass for a card, so boxes must have a minimum size.
    /// The hole covers up to 2% of the picture at 1x and 5% at 2x. Cards in the station cover about
    /// 5.5% at 1x and 12% at 1.5x. The minimum grows with zoom up to 1.5x, then stays, so a card far
    /// from a zoomed-in camera still counts.
    static func minimumCardArea(zoom: CGFloat) -> CGFloat {
        let scale = min(zoom / 1.5, 1)
        return 0.06 * scale * scale
    }

    static func isCardSized(_ rect: CGRect, zoom: CGFloat) -> Bool {
        rect.width * rect.height >= minimumCardArea(zoom: zoom)
    }

    /// Card boxes in camera buffer coordinates that are large enough and pass `accepts`.
    ///
    /// A flat card's upright box can come out slightly too wide to be accepted, so sideways is tried
    /// whenever no upright box is accepted. `sideways` searches the buffer as delivered.
    static func liveBoxes(
        zoom: CGFloat = 1, accepts: (CGRect) -> Bool = { _ in true },
        upright: () -> [CardBoundingBox], sideways: () -> [CardBoundingBox]
    ) -> [CardBoundingBox] {
        func accepted(_ boxes: [CardBoundingBox]) -> [CardBoundingBox] {
            boxes.filter { isCardSized($0.rect, zoom: zoom) && accepts($0.rect) }
        }
        let found = accepted(upright().map {
            CardBoundingBox(rect: sidewaysRect(fromUpright: $0.rect), confidence: $0.confidence)
        })
        return found.isEmpty ? accepted(sideways()) : found
    }

    /// Every card box in photo coordinates, whatever its size. Sideways cards count when none is upright.
    static func photoBoxes(upright: () -> [CardBoundingBox], sideways: () -> [CardBoundingBox]) -> [CGRect] {
        let found = upright().map(\.rect)
        return found.isEmpty ? sideways().map { uprightRect(fromSideways: $0.rect) } : found
    }

    /// The best card box in photo coordinates. `sideways` searches the photo turned counter-clockwise.
    /// Automatic photos require a card-sized box. Manual ones keep a small upright box.
    static func photoBox(
        zoom: CGFloat = 1, requiresCardSize: Bool = false,
        upright: () -> [CardBoundingBox], sideways: () -> [CardBoundingBox]
    ) -> CGRect? {
        let found = upright().filter { !requiresCardSize || isCardSized($0.rect, zoom: zoom) }
        if let best = found.max(by: { $0.confidence < $1.confidence }) { return best.rect }
        return sideways().filter { isCardSized($0.rect, zoom: zoom) }
            .max(by: { $0.confidence < $1.confidence })
            .map { uprightRect(fromSideways: $0.rect) }
    }

    /// Top-left-origin boxes: the top edge of the upright view is the left edge of the sideways one.
    private static func sidewaysRect(fromUpright rect: CGRect) -> CGRect {
        CGRect(x: rect.minY, y: 1 - rect.maxX, width: rect.height, height: rect.width)
    }

    private static func uprightRect(fromSideways rect: CGRect) -> CGRect {
        CGRect(x: 1 - rect.maxY, y: rect.minX, width: rect.height, height: rect.width)
    }
}
