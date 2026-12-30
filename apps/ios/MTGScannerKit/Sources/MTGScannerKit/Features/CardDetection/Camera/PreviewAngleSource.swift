import AVFoundation

/// Reports how far the camera picture must turn to look upright on screen.
///
/// The angle belongs to the camera and the screen showing it. It can't be worked out from the
/// interface orientation: a foldable phone's inner screen is not lined up with its cameras.
@MainActor
protocol PreviewAngleSource: AnyObject {
    var previewAngle: CGFloat { get }
    func observePreviewAngle(_ handler: @escaping @MainActor (CGFloat) -> Void) -> NSKeyValueObservation
}

extension AVCaptureDevice.RotationCoordinator: PreviewAngleSource {
    var previewAngle: CGFloat { videoRotationAngleForHorizonLevelPreview }

    func observePreviewAngle(_ handler: @escaping @MainActor (CGFloat) -> Void) -> NSKeyValueObservation {
        observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { _, change in
            guard let angle = change.newValue else { return }
            // AVFoundation delivers this update on the main queue.
            MainActor.assumeIsolated { handler(angle) }
        }
    }
}
