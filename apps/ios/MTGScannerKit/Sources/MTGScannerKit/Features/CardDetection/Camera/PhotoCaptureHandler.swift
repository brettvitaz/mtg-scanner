import AVFoundation
import UIKit

/// Owns the completion and AVCapturePhotoCaptureDelegate for exactly one photo capture.
///
/// By making each capture its own delegate, a stale AVFoundation callback can never
/// reach a different capture's completion — it only talks to the object it was given.
///
/// Both `cancel()` and `photoOutput(_:didFinishProcessingPhoto:)` are serialized through
/// `sessionQueue` so the `completion` slot has a single writer at a time.
final class PhotoCaptureHandler: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {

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
        onDone(self)
        DispatchQueue.main.async { pending?(.failure(failure)) }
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
        // Serialize completion mutation onto sessionQueue so cancel() and this delegate
        // callback cannot race — only one of them will find a non-nil completion.
        let payload: RecognitionImagePayload?
        if error == nil,
           let photoData = photo.fileDataRepresentation(),
           let image = UIImage(data: photoData) {
            payload = .cameraCapture(image: image, data: photoData)
        } else {
            payload = nil
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let pending = self.completion
            self.completion = nil
            self.onDone(self)
            guard let pending else { return }
            DispatchQueue.main.async { pending(payload.map { .success($0) } ?? .failure(.unavailable)) }
        }
    }
}
