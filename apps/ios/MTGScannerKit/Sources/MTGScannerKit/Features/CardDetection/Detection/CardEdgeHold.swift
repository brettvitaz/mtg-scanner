import CoreGraphics
import Foundation

/// Keeps an outline on a card's outer edge, and still while phone and card are still.
///
/// Vision's finds of a still card change from frame to frame. They show its outer edge, a printed frame inside its
/// border, an edge that lies a little beside the card, or a crooked mix of these. This remembers one outline and
/// ignores such changes.
/// A card that really gets smaller or larger, or moves, is still followed.
///
/// The limits were tried out with the finds from three screen recordings, see `CardEdgeHoldTests`.
struct CardEdgeHold {
    /// Sizes are shares of the outline's area. A smaller change is the same edge, seen a little differently.
    private static let sameEdge: CGFloat = 0.02
    /// Finds of this size or larger are so close to the outline that waiting for a while can't be far off.
    private static let nearEdge: CGFloat = 0.925
    /// Frames inside a card's border, also crooked ones, covered at least 0.65 of it in the recordings.
    private static let smallestInnerFrame: CGFloat = 0.6
    /// The same while the card moves. It may get smaller then.
    private static let smallestMovingInnerFrame: CGFloat = 0.75
    /// The same for a find around the current outline, seen from the inside.
    private static let largestOuterEdge = 1 / smallestInnerFrame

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
    private static let longestHold: TimeInterval = 3
    /// The same while the card moves.
    private static let longestMovingHold: TimeInterval = 0.5
    /// The outline goes to another one sooner when that one is in most of the recent looks and the outline in few.
    /// Then the outline was a mistake, or the card was swapped.
    private static let smallestShareOfLooks = 0.15
    private static let shareOfAnotherOutline = 0.5
    private static let recentTime: TimeInterval = 1
    /// A new outline gets this long before its share of the looks counts.
    private static let shortestHold: TimeInterval = 0.25
    /// Corners this close, as a share of the card's size, are the same outline.
    private static let sameCorner: CGFloat = 0.01
    /// Opposite edges of a card are nearly parallel. A find that is this much worse than the outline, in radians,
    /// has a wrong corner.
    private static let crooked: CGFloat = 2 * .pi / 180
    /// Two larger finds that are further apart don't confirm each other.
    private static let longestWaitForSecondLook: TimeInterval = 0.5

    private var edge: DetectedCard
    /// When Vision last found the outline, and when it last found that or something close to it.
    private var seenAt: TimeInterval
    private var seenNearbyAt: TimeInterval
    /// Since when the outline is about where it is now.
    private var heldSince: TimeInterval

    private var lastFind: DetectedCard
    /// Looks in a row that were larger than the one before. Negative for smaller ones.
    private var resizingLooks = 0
    private var largerFind: DetectedCard?
    private var recentFinds: [DetectedCard]

    /// Where the card was when it last moved.
    private var restingPlace: DetectedCard
    private var movingUntil = -TimeInterval.infinity

    init(_ find: DetectedCard) {
        edge = find
        seenAt = find.timestamp
        seenNearbyAt = find.timestamp
        heldSince = find.timestamp
        lastFind = find
        recentFinds = [find]
        restingPlace = find
    }

    /// Returns where the card's outer edge is, given the newest find.
    mutating func outerEdge(for find: DetectedCard) -> DetectedCard {
        let find = find.namingCorners(like: edge)
        remember(find)
        let previousLarger = largerFind
        largerFind = nil

        let isMoving = updateMoving(with: find)
        let size = find.area / max(edge.area, .leastNormalMagnitude)
        if isResizing || Self.isTurned(from: edge, to: find) { return follow(find) }

        let move = Self.sharedMove(from: edge, to: find)
        if Self.share(of: move, in: edge.boundingBox) > Self.realMove {
            guard size < 1 - Self.sameEdge, mayBeInnerFrame(find, size: size, isMoving: isMoving) else {
                return follow(find)
            }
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
            return find.timestamp - seenAt < Self.longestHold ? edge : follow(find)
        }
        if size > 1, size < Self.largestOuterEdge {
            // One larger find can be a mistake. The next look tells.
            if let previousLarger, Self.isConfirmed(previousLarger, by: find) { return follow(find) }
            largerFind = find
            return edge
        }
        return size < 1 && mayBeInnerFrame(find, size: size, isMoving: isMoving) ? edge : follow(find)
    }

    private mutating func follow(_ find: DetectedCard) -> DetectedCard {
        if !Self.isSame(edge, find, within: 2 * Self.sameCorner) { heldSince = find.timestamp }
        edge = find
        seenAt = find.timestamp
        seenNearbyAt = find.timestamp
        return find
    }

    private mutating func remember(_ find: DetectedCard) {
        switch Self.resize(from: lastFind, to: find) {
        case .none: resizingLooks = 0
        case .larger: resizingLooks = max(resizingLooks, 0) + 1
        case .smaller: resizingLooks = min(resizingLooks, 0) - 1
        }
        lastFind = find
        recentFinds.removeAll { find.timestamp - $0.timestamp >= Self.recentTime }
        recentFinds.append(find)
    }

    private var isResizing: Bool { abs(resizingLooks) >= Self.looksToResize }

    private mutating func updateMoving(with find: DetectedCard) -> Bool {
        let move = Self.share(of: Self.sharedMove(from: restingPlace, to: find), in: restingPlace.boundingBox)
        if move > Self.realMove || isResizing || Self.isTurned(from: restingPlace, to: find) {
            movingUntil = find.timestamp + Self.movingTime
            restingPlace = find
        }
        let isMoving = find.timestamp < movingUntil
        if !isMoving { restingPlace = edge }
        return isMoving
    }

    /// A card that comes closer is larger again in the second look.
    private static func isConfirmed(_ first: DetectedCard, by second: DetectedCard) -> Bool {
        second.timestamp - first.timestamp < longestWaitForSecondLook && second.area > first.area * (1 - sameEdge)
    }

    private func mayBeInnerFrame(_ find: DetectedCard, size: CGFloat, isMoving: Bool) -> Bool {
        let smallest = isMoving ? Self.smallestMovingInnerFrame : Self.smallestInnerFrame
        let longest = isMoving ? Self.longestMovingHold : Self.longestHold
        guard size > smallest, find.timestamp - seenNearbyAt < longest else { return false }
        return Self.crookedness(of: find) > Self.crookedness(of: edge) + Self.crooked || !isReplaced(by: find)
    }

    /// Whether Vision now finds another outline most of the time, and hardly ever this one.
    private func isReplaced(by find: DetectedCard) -> Bool {
        guard find.timestamp - heldSince >= Self.shortestHold else { return false }
        let finds = recentFinds.filter { $0.timestamp >= heldSince }
        let ownCount = finds.filter { $0.area >= edge.area * Self.nearEdge }.count
        let otherCount = finds.filter { Self.isSame($0, find, within: Self.sameCorner) }.count
        return Double(ownCount) < Double(finds.count) * Self.smallestShareOfLooks
            && Double(otherCount) >= Double(finds.count) * Self.shareOfAnotherOutline
    }
}

// MARK: - Moves

extension CardEdgeHold {
    /// How far the whole card moved. Vision sometimes finds a card's inner frame instead of its border, or a wrong
    /// corner. That moves single corners, so only what all four have in common counts.
    static func sharedMove(from old: DetectedCard, to new: DetectedCard) -> CGVector {
        let moves = cornerMoves(from: old, to: new)
        return CGVector(dx: shared(moves.map(\.dx)), dy: shared(moves.map(\.dy)))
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
        let corners = card.corners
        return zip(corners, corners.dropFirst() + corners.prefix(1)).map { start, end in
            atan2(end.y - start.y, (end.x - start.x) * RectangleFilter.bufferAspectRatio)
        }
    }

    private static func shared(_ moves: [CGFloat]) -> CGFloat {
        guard moves.allSatisfy({ $0 > 0 }) || moves.allSatisfy({ $0 < 0 }) else { return 0 }
        return moves.min { abs($0) < abs($1) } ?? 0
    }

    private static func cornerMoves(from old: DetectedCard, to new: DetectedCard) -> [CGVector] {
        zip(old.corners, new.corners).map { CGVector(dx: $1.x - $0.x, dy: $1.y - $0.y) }
    }

    private static func isSame(_ one: DetectedCard, _ other: DetectedCard, within limit: CGFloat) -> Bool {
        cornerMoves(from: one, to: other).allSatisfy { share(of: $0, in: one.boundingBox) < limit }
    }

    private enum Resize { case none, larger, smaller }

    /// A card that comes closer or moves away changes at all four corners. Other changes are another find.
    private static func resize(from old: DetectedCard, to new: DetectedCard) -> Resize {
        let change = new.area / max(old.area, .leastNormalMagnitude) - 1
        guard abs(change) > resizePerLook else { return .none }
        let moves = cornerMoves(from: old, to: new)
        let middle = CGVector(dx: moves.map(\.dx).reduce(0, +) / 4, dy: moves.map(\.dy).reduce(0, +) / 4)
        let center = CGPoint(x: old.corners.map(\.x).reduce(0, +) / 4, y: old.corners.map(\.y).reduce(0, +) / 4)
        let outward = zip(old.corners, moves).flatMap { corner, move in
            [(corner.x - center.x) * (move.dx - middle.dx), (corner.y - center.y) * (move.dy - middle.dy)]
        }
        if change > 0, outward.allSatisfy({ $0 > 0 }) { return .larger }
        if change < 0, outward.allSatisfy({ $0 < 0 }) { return .smaller }
        return .none
    }

    /// The angle between opposite edges, for the pair that is closer to parallel. A phone held at an angle sees one
    /// pair run together.
    private static func crookedness(of card: DetectedCard) -> CGFloat {
        let angles = edgeAngles(of: card)
        return min(
            abs((angles[0] - angles[2]).remainder(dividingBy: .pi)),
            abs((angles[1] - angles[3]).remainder(dividingBy: .pi)))
    }
}

private extension DetectedCard {
    /// From the top left one clockwise.
    var corners: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }

    var area: CGFloat { RectangleFilter.area(of: boundingBox) }

    /// Vision may name the corners of the same card in another order from look to look.
    func namingCorners(like other: DetectedCard) -> DetectedCard {
        let orders = (0..<4).map { start in (0..<4).map { corners[($0 + start) % 4] } }
        let distances = orders.map { order in
            zip(order, other.corners).map { abs($0.x - $1.x) + abs($0.y - $1.y) }.reduce(0, +)
        }
        guard let best = distances.indices.min(by: { distances[$0] < distances[$1] }), best != 0 else { return self }
        let order = orders[best]
        return DetectedCard(
            boundingBox: boundingBox, topLeft: order[0], topRight: order[1],
            bottomRight: order[2], bottomLeft: order[3], confidence: confidence, timestamp: timestamp)
    }

    func moved(by move: CGVector) -> DetectedCard {
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + move.dx, y: point.y + move.dy) }
        return DetectedCard(
            boundingBox: boundingBox.offsetBy(dx: move.dx, dy: move.dy),
            topLeft: moved(topLeft), topRight: moved(topRight),
            bottomRight: moved(bottomRight), bottomLeft: moved(bottomLeft),
            confidence: confidence, timestamp: timestamp)
    }
}
