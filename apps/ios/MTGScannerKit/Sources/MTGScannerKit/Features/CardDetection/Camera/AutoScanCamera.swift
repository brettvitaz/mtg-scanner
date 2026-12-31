import AVFoundation

/// Which lens takes the photos. This is the only place that decides it. See ADR 0007.
enum AutoScanCamera: String, Sendable {
    /// The main lens.
    case standard
    /// The ultra-wide lens where it can focus up close, otherwise the main lens.
    case automatic

    /// Table shows whole pages, where the ultra-wide lens blurs the text. In Station the top of a growing stack
    /// comes too close for the main lens.
    init(for mode: DetectionMode) {
        switch mode {
        case .scan: self = .standard
        case .auto: self = .automatic
        }
    }

    func preferredDeviceType(closeUpAvailable: Bool) -> AVCaptureDevice.DeviceType {
        self == .automatic && closeUpAvailable ? .builtInUltraWideCamera : .builtInWideAngleCamera
    }

    static func closeUpDevice() -> AVCaptureDevice? {
        guard let device = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back),
              device.isFocusModeSupported(.autoFocus), device.isFocusModeSupported(.continuousAutoFocus),
              supportsCapture(device), !device.activeFormat.supportedMaxPhotoDimensions.isEmpty else { return nil }
        return device
    }

    private static func supportsCapture(_ device: AVCaptureDevice) -> Bool {
        guard let input = try? AVCaptureDeviceInput(device: device) else { return false }
        let session = AVCaptureSession()
        let video = AVCaptureVideoDataOutput()
        let photo = AVCapturePhotoOutput()
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        guard session.canSetSessionPreset(.hd1920x1080), session.canAddOutput(video) else { return false }
        session.sessionPreset = .hd1920x1080
        session.addOutput(video)
        guard session.canAddOutput(photo) else { return false }
        session.addOutput(photo)
        return true
    }
}

extension AutoScanCamera {
    /// The main lens offers photos of up to 48 MP, and finding the cards in one takes over 1 GB of memory.
    private static let mostPixels: Int64 = 13_000_000

    static func photoDimensions(
        from supported: [CMVideoDimensions], lens: AVCaptureDevice.DeviceType
    ) -> [CMVideoDimensions] {
        guard lens != .builtInUltraWideCamera else { return supported }
        let small = supported.filter { Int64($0.width) * Int64($0.height) <= mostPixels }
        return small.isEmpty ? supported : small
    }
}
