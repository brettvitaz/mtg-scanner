import CoreGraphics
import Foundation

/// Keeps an outline on a card's outer edge.
///
/// Vision finds a card's outer edge in one frame and a printed frame inside its border in the next, also when phone
/// and card are still. This remembers the outer edge, so that the outline doesn't jump in and out of the border.
/// A card that really gets smaller or larger, or moves, is still followed.
struct CardEdgeHold {
    /// Share of the outline's area. A smaller change is the same edge, seen a little differently.
    private static let sameEdge: CGFloat = 0.02
    /// Frames inside a card's border cover at least about 0.8 of it. Anything smaller is not one of them.
    private static let smallestInnerFrame: CGFloat = 0.78
    /// The same for a find around the current outline, seen from the inside.
    private static let largestOuterEdge: CGFloat = 1.3
    /// How far an inner frame may stick out, as a share of the outer one's width or height.
    private static let tolerance: CGFloat = 0.005
    /// Inner frames jump between a few sizes. A card that moves away gets smaller in every look.
    private static let looksToShrink = 3
    private static let shrinkPerLook: CGFloat = 0.005
    /// Without another look at the outer edge, the outline goes to what Vision does find.
    private static let longestHold: TimeInterval = 0.5
    /// The outer edge has to be in this share of the recent looks. Otherwise it was a mistake that comes back.
    /// In the recording behind `CardEdgeHoldTests`, it was in 3 of 16 looks at its rarest.
    private static let smallestShareOfLooks = 0.15
    private static let recentTime: TimeInterval = 2
    /// Two larger finds that are further apart don't confirm each other.
    private static let longestWaitForSecondLook: TimeInterval = 0.5

    private var edge: DetectedCard
    private var lastFind: DetectedCard
    private var shrinkingLooks = 0
    private var largerFind: Look?
    private var recentLooks: [Look]

    private struct Look {
        let area: CGFloat
        let timestamp: TimeInterval

        init(_ find: DetectedCard) {
            area = RectangleFilter.area(of: find.boundingBox)
            timestamp = find.timestamp
        }
    }

    init(_ find: DetectedCard) {
        edge = find
        lastFind = find
        recentLooks = [Look(find)]
    }

    /// Returns where the card's outer edge is, given the newest find.
    mutating func outerEdge(for find: DetectedCard) -> DetectedCard {
        remember(find)
        let previousLarger = largerFind
        largerFind = nil
        if isLargerFind(find.boundingBox) {
            // One larger find can be a mistake. The next look tells.
            guard let previousLarger, Self.isConfirmed(previousLarger, by: Look(find)) else {
                largerFind = Look(find)
                return edge
            }
        } else if isInnerFrame(find.boundingBox, at: find.timestamp) {
            return edge
        }
        edge = find
        return find
    }

    private mutating func remember(_ find: DetectedCard) {
        let look = Look(find), lastBox = lastFind.boundingBox
        let isShrinking = look.area < RectangleFilter.area(of: lastBox) * (1 - Self.shrinkPerLook)
            && Self.isInside(find.boundingBox, lastBox)
        shrinkingLooks = isShrinking ? shrinkingLooks + 1 : 0
        lastFind = find
        recentLooks.removeAll { look.timestamp - $0.timestamp >= Self.recentTime }
        recentLooks.append(look)
    }

    /// A card that comes closer is larger again in the second look.
    private static func isConfirmed(_ first: Look, by second: Look) -> Bool {
        second.timestamp - first.timestamp < longestWaitForSecondLook
            && second.area > first.area * (1 - sameEdge)
    }

    private func isLargerFind(_ box: CGRect) -> Bool {
        let size = relativeSize(of: box)
        return size > 1 + Self.sameEdge && size < Self.largestOuterEdge && Self.isInside(edge.boundingBox, box)
    }

    private func isInnerFrame(_ box: CGRect, at timestamp: TimeInterval) -> Bool {
        let size = relativeSize(of: box)
        return size < 1 - Self.sameEdge && size > Self.smallestInnerFrame
            && Self.isInside(box, edge.boundingBox)
            && shrinkingLooks < Self.looksToShrink
            && timestamp - edge.timestamp < Self.longestHold
            && isEdgeSeenOften
    }

    private var isEdgeSeenOften: Bool {
        let smallest = RectangleFilter.area(of: edge.boundingBox) * (1 - Self.sameEdge)
        let count = recentLooks.filter { $0.area >= smallest }.count
        return Double(count) >= Double(recentLooks.count) * Self.smallestShareOfLooks
    }

    private func relativeSize(of box: CGRect) -> CGFloat {
        let area = RectangleFilter.area(of: edge.boundingBox)
        return area > 0 ? RectangleFilter.area(of: box) / area : 0
    }

    private static func isInside(_ inner: CGRect, _ outer: CGRect) -> Bool {
        outer.insetBy(dx: -outer.width * tolerance, dy: -outer.height * tolerance).contains(inner)
    }
}
