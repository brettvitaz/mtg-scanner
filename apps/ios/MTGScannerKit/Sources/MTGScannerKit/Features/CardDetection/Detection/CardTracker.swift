import CoreGraphics
import Foundation

/// Stabilizes raw per-frame card detections using four techniques:
///
/// 1. **Identity matching** — each raw detection is matched to the nearest tracked
///    card (by IoU) so smoothing is applied per-card identity rather than per-slot.
///
/// 2. **EMA smoothing** — corner positions and bounding box are blended toward
///    new observations with `smoothingAlpha`. Lower alpha = smoother but laggier;
///    higher alpha = more responsive but jitterier. The further the whole card has
///    moved, the more of the new position counts; from `fullMove` on, all of it.
///
/// 3. **Presence hysteresis** — a card must appear in `confirmFrames` consecutive
///    processed frames before its overlay becomes visible. A confirmed track stays
///    visible through up to `gracePeriod` consecutive missed frames (covering brief
///    Vision detection gaps), and is removed after `dropFrames` total missed frames.
///    A card that isn't visible yet starts over after `newCardGracePeriod` missed frames.
///
/// 4. **Outer edge** — finds of a frame inside the card's border don't move the outline, see `CardEdgeHold`.
///
/// Must be called from a single serial queue (visionQueue in CardDetectionEngine).
final class CardTracker {

    // MARK: - Configuration

    /// EMA blend factor: fraction of the new observation applied each frame while a card is nearly still.
    /// Range 0…1. A card that moves gets more, see `fullMove`.
    var smoothingAlpha: CGFloat = 0.20

    /// The move, as a share of the card's size, from which an outline jumps straight to the new position.
    /// Smaller moves are blended, so a card held still doesn't tremble and a moving one doesn't trail behind.
    static let fullMove: CGFloat = 0.04

    /// Number of consecutive frames a new card must be detected before it is
    /// promoted to the visible set.
    var confirmFrames: Int = 10

    /// Number of consecutive frames a tracked card must be absent before it is
    /// fully removed from tracking.
    var dropFrames: Int = 10

    /// Number of consecutive missed frames a confirmed track tolerates while
    /// remaining visible. Covers brief Vision detection gaps without popping.
    var gracePeriod: Int = 3

    /// The same for a card that is not visible yet. Finds that come and go are often no cards, so this stays short.
    static let newCardGracePeriod = 3

    // MARK: - Private State

    private var tracks: [Track] = []

    // MARK: - Public API

    /// Feed raw detections for one processed frame; returns the stable visible set.
    func update(detections: [DetectedCard]) -> [DetectedCard] {
        matchAndSmooth(detections: detections)
        pruneDropped()
        return tracks.filter { $0.isVisible }.map { $0.smoothed }
    }

    // MARK: - Private

    private func matchAndSmooth(detections: [DetectedCard]) {
        var unmatched = detections

        // For each existing track, find the best matching detection by IoU.
        for track in tracks {
            let best = unmatched.enumerated().max(by: {
                RectangleFilter.iou($0.element.boundingBox, track.smoothed.boundingBox) <
                RectangleFilter.iou($1.element.boundingBox, track.smoothed.boundingBox)
            })

            if let (idx, detection) = best,
               RectangleFilter.iou(detection.boundingBox, track.smoothed.boundingBox) > 0.30 {
                track.update(with: detection, alpha: smoothingAlpha)
                unmatched.remove(at: idx)
            } else {
                track.markMissed(dropFrames: dropFrames)
            }
        }

        // Any detections not matched to an existing track become new candidates.
        for detection in unmatched {
            tracks.append(Track(initial: detection, confirmFrames: confirmFrames, gracePeriod: gracePeriod))
        }
    }

    private func pruneDropped() {
        tracks.removeAll { $0.shouldRemove }
    }
}

// MARK: - Track

/// Internal per-card tracking state.
private final class Track {

    // MARK: State

    private(set) var smoothed: DetectedCard
    private var edgeHold: CardEdgeHold
    private var missedFrames: Int = 0
    private var confirmedFrames: Int
    private let confirmThreshold: Int
    private let gracePeriod: Int

    /// Visible while confirmed AND within the grace period for missed frames.
    var isVisible: Bool { confirmedFrames >= confirmThreshold && missedFrames <= gracePeriod }

    /// Remove unconfirmed tracks once they exceed their grace period without a match.
    var shouldRemove: Bool {
        missedFrames > CardTracker.newCardGracePeriod && confirmedFrames < confirmThreshold
    }

    // MARK: Init

    init(initial: DetectedCard, confirmFrames: Int, gracePeriod: Int) {
        self.smoothed = initial
        self.edgeHold = CardEdgeHold(initial)
        self.confirmedFrames = 1
        self.confirmThreshold = confirmFrames
        self.gracePeriod = gracePeriod
    }

    // MARK: Update

    func update(with detection: DetectedCard, alpha: CGFloat) {
        missedFrames = 0
        if confirmedFrames < confirmThreshold {
            confirmedFrames += 1
        }
        // An earlier look only says that the card is still there, not where it is now.
        guard detection.timestamp > smoothed.timestamp else { return }
        let edge = edgeHold.outerEdge(for: detection)
        let rate = min(1, max(alpha, movedShare(to: edge) / CardTracker.fullMove))
        smoothed = blend(from: smoothed, to: edge, alpha: rate, timestamp: detection.timestamp)
    }

    func markMissed(dropFrames: Int) {
        missedFrames += 1
        if missedFrames > dropFrames {
            confirmedFrames = 0 // forces shouldRemove on next prune
        }
    }

    /// How far the whole card moved, as a share of its size. Vision sometimes finds a card's inner frame instead
    /// of its border. That moves single edges, so only what opposite edges have in common counts.
    private func movedShare(to detection: DetectedCard) -> CGFloat {
        let old = smoothed.boundingBox, new = detection.boundingBox
        guard old.width > 0, old.height > 0 else { return 0 }
        return max(Self.sharedMove(new.minX - old.minX, new.maxX - old.maxX) / old.width,
                   Self.sharedMove(new.minY - old.minY, new.maxY - old.maxY) / old.height)
    }

    private static func sharedMove(_ first: CGFloat, _ second: CGFloat) -> CGFloat {
        first * second > 0 ? min(abs(first), abs(second)) : 0
    }

    // MARK: EMA Blend

    private func blend(
        from old: DetectedCard, to new: DetectedCard, alpha: CGFloat, timestamp: TimeInterval
    ) -> DetectedCard {
        DetectedCard(
            boundingBox: blendRect(old.boundingBox, new.boundingBox, alpha: alpha),
            topLeft: blendPoint(old.topLeft, new.topLeft, alpha: alpha),
            topRight: blendPoint(old.topRight, new.topRight, alpha: alpha),
            bottomRight: blendPoint(old.bottomRight, new.bottomRight, alpha: alpha),
            bottomLeft: blendPoint(old.bottomLeft, new.bottomLeft, alpha: alpha),
            confidence: old.confidence * Float(1 - alpha) + new.confidence * Float(alpha),
            timestamp: timestamp
        )
    }

    private func blendPoint(_ a: CGPoint, _ b: CGPoint, alpha: CGFloat) -> CGPoint {
        CGPoint(x: a.x * (1 - alpha) + b.x * alpha,
                y: a.y * (1 - alpha) + b.y * alpha)
    }

    private func blendRect(_ a: CGRect, _ b: CGRect, alpha: CGFloat) -> CGRect {
        CGRect(x: a.minX   * (1 - alpha) + b.minX   * alpha,
               y: a.minY   * (1 - alpha) + b.minY   * alpha,
               width: a.width  * (1 - alpha) + b.width  * alpha,
               height: a.height * (1 - alpha) + b.height * alpha)
    }
}
