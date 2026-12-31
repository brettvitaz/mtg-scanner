import AVFoundation

/// Makes the same zoom show the same framing on the close-up and the main lens.
///
/// The app counts zoom from the close-up lens, which sees about twice as wide as the main lens. The main lens
/// therefore starts near 2x.
enum CameraLens {
    static func zoomScale(of device: AVCaptureDevice) -> CGFloat {
        guard device.deviceType != .builtInUltraWideCamera,
              let closeUp = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
        else { return 1 }
        return zoomScale(
            fieldOfView: device.activeFormat.geometricDistortionCorrectedVideoFieldOfView,
            closeUpFieldOfView: closeUp.activeFormat.geometricDistortionCorrectedVideoFieldOfView
        )
    }

    /// How many times larger a card looks through a lens than through the close-up lens from the same place.
    /// The fields of view are in degrees, and 0 when unknown.
    static func zoomScale(fieldOfView: Float, closeUpFieldOfView: Float) -> CGFloat {
        guard fieldOfView > 0, closeUpFieldOfView > fieldOfView, closeUpFieldOfView < 180 else { return 1 }
        func halfWidth(_ degrees: Float) -> CGFloat { tan(CGFloat(degrees) * .pi / 360) }
        return halfWidth(closeUpFieldOfView) / halfWidth(fieldOfView)
    }
}

extension AutoScanCamera {
    /// The main lens offers photos of up to 48 MP, and finding the cards in one takes over 1 GB of memory.
    private static let mostPixels: Int64 = 13_000_000

    func photoDimensions(from supported: [CMVideoDimensions]) -> [CMVideoDimensions] {
        guard self == .standard else { return supported }
        let small = supported.filter { Int64($0.width) * Int64($0.height) <= Self.mostPixels }
        return small.isEmpty ? supported : small
    }
}
