import CoreGraphics
import Foundation

/// Keeps an outline on a card's outer edge, and still while phone and card are still.
///
/// Vision's finds of a still card change from frame to frame. They show its outer edge, a printed frame inside its
/// border, or an edge that lies a little beside the card. This remembers one outline and ignores such changes.
/// A card that really gets smaller or larger, or moves, is still followed.
///
/// The limits were tried out with the finds from two screen recordings, see `CardEdgeHoldTests`.
struct CardEdgeHold {
    /// Sizes are shares of the outline's area. A smaller change is the same edge, seen a little differently.
    private static let sameEdge: CGFloat = 0.02
    /// Finds of this size or larger are so close to the outline that waiting for a while can't be far off.
    private static let nearEdge: CGFloat = 0.925
    /// Frames inside a card's border cover at least about 0.8 of it. Anything smaller is not one of them.
    private static let smallestInnerFrame: CGFloat = 0.78
    /// The same for a find around the current outline, seen from the inside.
    private static let largestOuterEdge: CGFloat = 1.3

    /// A move of the whole card, as a share of its size, that is more than noise.
    private static let realMove: CGFloat = 0.01
    /// The same for a turn, in radians. Still cards stayed below 0.15 degrees in the second recording.
    private static let realTurn: CGFloat = 0.5 * .pi / 180
    /// A card that moved is followed closely for this long.
    private static let movingTime: TimeInterval = 0.5
    /// Finds of a still card jump between a few sizes. One that moves away or comes closer changes in every look.
    private static let looksToResize = 3
    private static let resizePerLook: CGFloat = 0.005

    /// Without another look at the outline, or one close to it, it goes to what Vision does find.
    private static let longestHold: TimeInterval = 0.5
    /// The same when Vision finds only something close to it.
    private static let longestHoldNearby: TimeInterval = 3
    /// The outline has to be in this share of the recent looks. Otherwise it was a mistake that comes back.
    private static let smallestShareOfLooks = 0.15
    private static let recentTime: TimeInterval = 2
    /// Two larger finds that are further apart don't confirm each other.
    private static let longestWaitForSecondLook: TimeInterval = 0.5

    private var edge: DetectedCard
    /// When Vision last found the outline, and when it last found that or something close to it.
    private var seenAt: TimeInterval
    private var seenNearbyAt: TimeInterval

    private var lastFind: DetectedCard
    /// Looks in a row that were larger than the one before. Negative for smaller ones.
    private var resizingLooks = 0
    private var largerFind: Look?
    private var recentLooks: [Look]

    /// Where the card was when it last moved.
    private var restingPlace: DetectedCard
    private var movingUntil = -TimeInterval.infinity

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
        seenAt = find.timestamp
        seenNearbyAt = find.timestamp
        lastFind = find
        recentLooks = [Look(find)]
        restingPlace = find
    }

    /// Returns where the card's outer edge is, given the newest find.
    mutating func outerEdge(for find: DetectedCard) -> DetectedCard {
        remember(find)
        let previousLarger = largerFind
        largerFind = nil

        let isMoving = updateMoving(with: find)
        let size = Look(find).area / max(RectangleFilter.area(of: edge.boundingBox), .leastNormalMagnitude)
        if isResizing || Self.isTurned(from: edge, to: find) { return follow(find) }

        let move = Self.sharedMove(from: edge.boundingBox, to: find.boundingBox)
        if Self.share(of: move, in: edge.boundingBox) > Self.realMove {
            guard size < 1 - Self.sameEdge, mayBeInnerFrame(size, at: find.timestamp) else { return follow(find) }
            edge = edge.moved(by: move)
            return edge
        }
        if abs(size - 1) <= Self.sameEdge {
            if isMoving { return follow(find) }
            seenAt = find.timestamp
            seenNearbyAt = find.timestamp
            return edge
        }
        if !isMoving, size > Self.nearEdge, size < 1 / Self.nearEdge {
            seenNearbyAt = find.timestamp
            return find.timestamp - seenAt < Self.longestHoldNearby ? edge : follow(find)
        }
        if size > 1, size < Self.largestOuterEdge {
            // One larger find can be a mistake. The next look tells.
            if let previousLarger, Self.isConfirmed(previousLarger, by: Look(find)) { return follow(find) }
            largerFind = Look(find)
            return edge
        }
        return size < 1 && mayBeInnerFrame(size, at: find.timestamp) ? edge : follow(find)
    }

    private mutating func follow(_ find: DetectedCard) -> DetectedCard {
        edge = find
        seenAt = find.timestamp
        seenNearbyAt = find.timestamp
        return find
    }

    private mutating func remember(_ find: DetectedCard) {
        let look = Look(find), last = Look(lastFind)
        let change = look.area - last.area
        if abs(change) <= last.area * Self.resizePerLook {
            resizingLooks = 0
        } else if change > 0 {
            resizingLooks = max(resizingLooks, 0) + 1
        } else {
            resizingLooks = min(resizingLooks, 0) - 1
        }
        lastFind = find
        recentLooks.removeAll { look.timestamp - $0.timestamp >= Self.recentTime }
        recentLooks.append(look)
    }

    private var isResizing: Bool { abs(resizingLooks) >= Self.looksToResize }

    private mutating func updateMoving(with find: DetectedCard) -> Bool {
        let oldBox = restingPlace.boundingBox
        let move = Self.share(of: Self.sharedMove(from: oldBox, to: find.boundingBox), in: oldBox)
        if move > Self.realMove || isResizing || Self.isTurned(from: restingPlace, to: find) {
            movingUntil = find.timestamp + Self.movingTime
            restingPlace = find
        }
        let isMoving = find.timestamp < movingUntil
        if !isMoving { restingPlace = edge }
        return isMoving
    }

    /// A card that comes closer is larger again in the second look.
    private static func isConfirmed(_ first: Look, by second: Look) -> Bool {
        second.timestamp - first.timestamp < longestWaitForSecondLook
            && second.area > first.area * (1 - sameEdge)
    }

    private func mayBeInnerFrame(_ size: CGFloat, at timestamp: TimeInterval) -> Bool {
        size > Self.smallestInnerFrame && timestamp - seenNearbyAt < Self.longestHold && isEdgeSeenOften
    }

    private var isEdgeSeenOften: Bool {
        let smallest = RectangleFilter.area(of: edge.boundingBox) * Self.nearEdge
        let count = recentLooks.filter { $0.area >= smallest }.count
        return Double(count) >= Double(recentLooks.count) * Self.smallestShareOfLooks
    }
}

// MARK: - Moves

extension CardEdgeHold {
    /// How far the whole card moved. Vision sometimes finds a card's inner frame instead of its border. That moves
    /// single edges, so only what opposite edges have in common counts.
    static func sharedMove(from old: CGRect, to new: CGRect) -> CGVector {
        CGVector(
            dx: shared(new.minX - old.minX, new.maxX - old.maxX),
            dy: shared(new.minY - old.minY, new.maxY - old.maxY))
    }

    /// The move as a share of the card's size.
    static func share(of move: CGVector, in box: CGRect) -> CGFloat {
        guard box.width > 0, box.height > 0 else { return 0 }
        return max(abs(move.dx) / box.width, abs(move.dy) / box.height)
    }

    /// Whether the whole card turned. Its upright box can stay the same then. Vision often finds a single edge at
    /// another angle, so only a turn that all edges share counts.
    private static func isTurned(from old: DetectedCard, to new: DetectedCard) -> Bool {
        let turns = zip(edgeAngles(of: old), edgeAngles(of: new)).map { old, new in
            // Vision may also name the corners in another order, which is no turn.
            (new - old).remainder(dividingBy: .pi / 2)
        }
        return turns.allSatisfy { $0 > realTurn } || turns.allSatisfy { $0 < -realTurn }
    }

    private static func edgeAngles(of card: DetectedCard) -> [CGFloat] {
        let corners = [card.topLeft, card.topRight, card.bottomRight, card.bottomLeft]
        return zip(corners, corners.dropFirst() + corners.prefix(1)).map { start, end in
            atan2(end.y - start.y, (end.x - start.x) * RectangleFilter.bufferAspectRatio)
        }
    }

    private static func shared(_ first: CGFloat, _ second: CGFloat) -> CGFloat {
        guard first * second > 0 else { return 0 }
        return abs(first) < abs(second) ? first : second
    }
}

private extension DetectedCard {
    func moved(by move: CGVector) -> DetectedCard {
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + move.dx, y: point.y + move.dy) }
        return DetectedCard(
            boundingBox: boundingBox.offsetBy(dx: move.dx, dy: move.dy),
            topLeft: moved(topLeft), topRight: moved(topRight),
            bottomRight: moved(bottomRight), bottomLeft: moved(bottomLeft),
            confidence: confidence, timestamp: timestamp)
    }
}
