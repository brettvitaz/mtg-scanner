import AVFoundation
import OSLog
import UIKit

/// Owns the completion and AVCapturePhotoCaptureDelegate for exactly one photo capture.
///
/// By making each capture its own delegate, a stale AVFoundation callback can never
/// reach a different capture's completion — it only talks to the object it was given.
///
/// Both `cancel()` and `photoOutput(_:didFinishProcessingPhoto:)` are serialized through
/// `sessionQueue` so the `completion` slot has a single writer at a time.
final class PhotoCaptureHandler: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {

    private static let logger = Logger(subsystem: "com.mtgscanner", category: "CameraFocus")

    let generation: Int
    private let maxPhotoDimensions: CMVideoDimensions
    private var completion: (@Sendable (CameraCaptureResult) -> Void)?
    private let sessionQueue: DispatchQueue
    private let onDone: @Sendable (PhotoCaptureHandler) -> Void

    init(
        generation: Int,
        maxPhotoDimensions: CMVideoDimensions,
        completion: @escaping @Sendable (CameraCaptureResult) -> Void,
        sessionQueue: DispatchQueue,
        onDone: @escaping @Sendable (PhotoCaptureHandler) -> Void
    ) {
        self.generation = generation
        self.maxPhotoDimensions = maxPhotoDimensions
        self.completion = completion
        self.sessionQueue = sessionQueue
        self.onDone = onDone
    }

    func issueCapture(to output: AVCapturePhotoOutput) {
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        if maxPhotoDimensions.width > 0 {
            settings.maxPhotoDimensions = maxPhotoDimensions
        }
        let supportsQuality = output.maxPhotoQualityPrioritization.rawValue >=
            AVCapturePhotoOutput.QualityPrioritization.quality.rawValue
        if supportsQuality {
            settings.photoQualityPrioritization = .quality
        }
        output.capturePhoto(with: settings, delegate: self)
    }

    /// Called by `stop()` (on sessionQueue) to resolve the pending continuation with an unavailable failure.
    func cancel() {
        fail(.unavailable)
    }

    func fail(_ failure: CameraCaptureFailure) {
        let pending = completion
        completion = nil
        // First, because a lens change that waits for the photo runs in `onDone`.
        DispatchQueue.main.async { pending?(.failure(failure)) }
        onDone(self)
    }

    /// Always the last callback. A lens change waits for the photo, so one that never arrived must end here.
    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        sessionQueue.async { [weak self] in
            guard let self, self.completion != nil else { return }
            self.fail(.unavailable)
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let payload = self.payload(from: photo, error: error)
        // Serialize completion mutation onto sessionQueue so cancel() and this delegate
        // callback cannot race — only one of them will find a non-nil completion.
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let pending = self.completion
            self.completion = nil
            DispatchQueue.main.async { pending?(payload.map { .success($0) } ?? .failure(.unavailable)) }
            self.onDone(self)
        }
    }

    /// Nil if the photo can't be used. The log then says why, because the user only sees that the capture failed.
    private func payload(from photo: AVCapturePhoto, error: Error?) -> RecognitionImagePayload? {
        if let error = error as NSError? {
            Self.logger.error("""
                Capture \(self.generation) failed: \(error.domain, privacy: .public) \(error.code) \
                \(error.localizedDescription, privacy: .public)
                """)
            return nil
        }
        let data = photo.fileDataRepresentation()
        guard let data, let image = UIImage(data: data) else {
            Self.logger.error("Capture \(self.generation) failed: unreadable photo, \(data?.count ?? 0) bytes")
            return nil
        }
        return .cameraCapture(image: image, data: data)
    }
}
