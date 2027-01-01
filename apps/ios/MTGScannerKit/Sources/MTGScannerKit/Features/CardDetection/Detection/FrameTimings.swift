#if DEBUG
import Foundation

/// Logs how long live frames take, so that a phone's own log shows whether outlines keep up with the camera.
final class FrameTimings: @unchecked Sendable {
    enum Step: String, CaseIterable {
        /// From the camera's hand-over until work on the frame starts.
        case wait
        /// The rectangle search of the frame and one part of it.
        case search
        /// Everything done for the frame before its outlines are known.
        case frame
        /// The card model, which runs beside the frames.
        case model
    }

    static let framesPerSummary = 30

    private let lock = NSLock()
    private var milliseconds: [Step: [Double]] = [:]
    private var skipped = 0

    func record(_ step: Step, since start: ContinuousClock.Instant) {
        record(step, milliseconds: (ContinuousClock.now - start) / .milliseconds(1))
    }

    func record(_ step: Step, milliseconds value: Double) {
        lock.withLock { milliseconds[step, default: []].append(value) }
    }

    func recordSkippedFrame() {
        lock.withLock { skipped += 1 }
    }

    /// The typical and slowest times once enough frames are in, after which counting starts over.
    func nextSummary() -> String? {
        lock.withLock {
            guard milliseconds[.frame, default: []].count >= Self.framesPerSummary else { return nil }
            defer {
                milliseconds = [:]
                skipped = 0
            }
            let steps = Step.allCases.compactMap { step -> String? in
                guard let times = milliseconds[step]?.sorted(), let slowest = times.last else { return nil }
                return String(format: "%@=%.1f/%.1f", step.rawValue, times[times.count / 2], slowest)
            }
            return "[FrameTime] ms typical/slowest \(steps.joined(separator: " ")) skipped=\(skipped)"
        }
    }
}
#endif
