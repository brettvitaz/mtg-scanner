import OSLog
import UIKit
import Vision

/// Finds crops of upside-down cards, going by the direction of their text.
enum CropOrientation {
    /// Letters read each way in one crop. Split cards and battles are held upright with their text
    /// running up the card, so that counts as upright and text running down as upside down.
    struct Letters: Equatable {
        var upright = 0
        var upsideDown = 0
    }

    private static let minimumLetters = 12
    private static let clearMajority = 2
    private static let logger = Logger(subsystem: "MTGScanner", category: "CardCrop")

    /// Cards on a table can face different ways, so each crop is judged by its own text. A crop with
    /// little text goes the way of the others.
    static func indicesUpsideDown(in crops: [UIImage]) -> [Int] {
        let letters = crops.map { $0.cgImage.map(letters(in:)) ?? Letters() }
        return zip(crops.indices, upsideDown(letters)).filter(\.1).map(\.0)
    }

    static func upsideDown(_ letters: [Letters]) -> [Bool] {
        let total = letters.reduce(into: Letters()) {
            $0.upright += $1.upright
            $0.upsideDown += $1.upsideDown
        }
        let most = isUpsideDown(total) ?? false
        return letters.map { isUpsideDown($0) ?? most }
    }

    /// Nil when there is too little text, or no clear direction.
    private static func isUpsideDown(_ letters: Letters) -> Bool? {
        let more = max(letters.upright, letters.upsideDown)
        let fewer = min(letters.upright, letters.upsideDown)
        guard more >= minimumLetters, more >= fewer * clearMajority else { return nil }
        return letters.upsideDown > letters.upright
    }

    private static func letters(in image: CGImage) -> Letters {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        return ((try? readLines(in: image)) ?? []).reduce(into: Letters()) { letters, line in
            let count = line.topCandidates(1).first?.string.filter(\.isLetter).count ?? 0
            let across = (line.topRight.x - line.topLeft.x) * width
            let up = (line.topRight.y - line.topLeft.y) * height
            if (abs(across) > abs(up) ? across : up) > 0 {
                letters.upright += count
            } else {
                letters.upsideDown += count
            }
        }
    }

    /// Vision sometimes fails while it loads its text model for the first time, so a failed read gets a second try.
    static func readLines(in image: CGImage) throws -> [VNRecognizedTextObservation] {
        try tryingTwice({ try read(image, attempt: $0) }, onFailure: report)
    }

    static func tryingTwice<Result>(
        _ read: (_ attempt: Int) throws -> Result,
        onFailure: (_ error: Error, _ attempt: Int, _ seconds: Double) -> Void
    ) throws -> Result {
        func attempt(_ number: Int) throws -> Result {
            let start = ContinuousClock.now
            do {
                return try read(number)
            } catch {
                onFailure(error, number, (ContinuousClock.now - start) / .seconds(1))
                throw error
            }
        }
        do { return try attempt(1) } catch { return try attempt(2) }
    }

    /// A failed read must not look like a card without text.
    private static func report(_ error: Error, attempt: Int, seconds: Double) {
        logger.error("Reading a crop failed at try \(attempt): \(String(describing: error), privacy: .public)")
#if DEBUG
        OfflineRunLog.standard.recordFailedRead(error, attempt: attempt, seconds: seconds)
#endif
    }

    /// When loading the text model fails, Vision fails at once for every further request of the same kind, until the
    /// app restarts. A request with an older revision makes it load the model again, and then the usual one works too.
    /// The older one's text isn't used, because it may miss small print.
    private static func read(_ image: CGImage, attempt: Int) throws -> [VNRecognizedTextObservation] {
        if attempt > 1 { _ = try? read(image, revision: VNRecognizeTextRequestRevision2) }
        return try read(image, revision: VNRecognizeTextRequestRevision3)
    }

    private static func read(_ image: CGImage, revision: Int) throws -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.revision = revision
        request.recognitionLevel = .accurate // The fast level can't tell upside-down text.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.automaticallyDetectsLanguage = false
        useCPU(for: request)
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results ?? []
    }

    /// As in `OfflineVision`: loading the text model for the Neural Engine can take many seconds.
    private static func useCPU(for request: VNRecognizeTextRequest) {
        guard let stages = try? request.supportedComputeStageDevices else { return }
        for (stage, devices) in stages {
            let cpu = devices.first { if case .cpu = $0 { true } else { false } }
            request.setComputeDevice(cpu, for: stage)
        }
    }

    static func turnedOver(_ image: UIImage) -> UIImage {
        guard let cgImage = image.cgImage, let turned = TurnedPhoto(cgImage, degrees: 180) else { return image }
        return UIImage(cgImage: turned.image)
    }
}
