import CoreGraphics

/// Looks for a card both upright and sideways.
///
/// The camera delivers live frames a quarter turn counter-clockwise from upright. The card model
/// misses many borderless cards that way, while some cards are only found sideways.
enum StationCardSearch {
    /// The hole in the scan station's floor can pass for a card at about 2% of the picture.
    /// Cards in the station cover at least 12%.
    static let minimumCardArea: CGFloat = 0.06

    static func isCardSized(_ rect: CGRect) -> Bool {
        rect.width * rect.height >= minimumCardArea
    }

    /// Card boxes in camera buffer coordinates. `sideways` searches the buffer as delivered.
    static func liveBoxes(
        upright: () -> [CardBoundingBox], sideways: () -> [CardBoundingBox]
    ) -> [CardBoundingBox] {
        let found = upright().filter { isCardSized($0.rect) }
        guard found.isEmpty else {
            return found.map { CardBoundingBox(rect: sidewaysRect(fromUpright: $0.rect), confidence: $0.confidence) }
        }
        return sideways().filter { isCardSized($0.rect) }
    }

    /// The best card box in photo coordinates. `sideways` searches the photo turned counter-clockwise.
    static func photoBox(upright: () -> [CardBoundingBox], sideways: () -> [CardBoundingBox]) -> CGRect? {
        if let best = upright().max(by: { $0.confidence < $1.confidence }) { return best.rect }
        return sideways().filter { isCardSized($0.rect) }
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
