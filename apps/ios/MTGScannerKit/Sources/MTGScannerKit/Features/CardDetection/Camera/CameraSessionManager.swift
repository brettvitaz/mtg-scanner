import AVFoundation
import os
import OSLog
import UIKit

/// Manages the `AVCaptureSession` lifecycle for real-time card detection.
///
/// Responsibilities:
/// - Configure the best available back camera for 1080p video output.
/// - Deliver `CMSampleBuffer` frames to `onFrame` on the session queue.
/// - Start and stop the session from outside the session queue safely.
/// Conforms to ``CameraFrameSource`` alongside the simulator-only ``FixtureFrameSource``.
final class CameraSessionManager: NSObject, CameraFrameSource, @unchecked Sendable {

    // MARK: - Public

    let session: AVCaptureSession
    @MainActor lazy var previewLayer = AVCaptureVideoPreviewLayer(session: session)
    private var captureVisible = false

    override convenience init() { self.init(session: AVCaptureSession()) }

    init(session: AVCaptureSession) {
        self.session = session
        super.init()
        observeRunning()
    }

    /// Called on the session queue for each delivered video frame.
    var onFrame: ((CMSampleBuffer) -> Void)?

    /// Called on the session queue for each delivered pixel buffer (CameraFrameSource).
    var onPixelBuffer: ((CVPixelBuffer, CMTime) -> Void)?

    /// Prefer the physical wide-angle sensor directly over virtual multi-lens devices.
    ///
    /// Virtual devices (triple, dual-wide, dual) switch between physical lenses automatically
    /// as zoom changes. Each switch interrupts the video stream, corrupting the motion
    /// reference frame and causing spurious detections. The wide-angle physical sensor
    /// never switches lenses — zoom is purely digital on that one sensor.
    static let preferredBackCameraTypes: [AVCaptureDevice.DeviceType] = [
        .builtInWideAngleCamera,
        .builtInDualCamera,
        .builtInDualWideCamera,
        .builtInTripleCamera
    ]

    // MARK: - Internal (visible for testing)

    /// Exposed so tests can flush the queue with `sync {}` to assert state after enqueued work completes.
    let sessionQueue = DispatchQueue(label: "com.mtgscanner.camera-session", qos: .userInitiated)

    /// Set to `true` in tests to simulate a running session without real hardware.
    /// In production this follows `session.isRunning` while a screen wants photos.
    var isSessionReady = false
    // Confined to sessionQueue; navigation from an outgoing tab must not stop the new owner.
    var activeFrameOwner: UUID?
    var zoomRampGeneration = 0

    /// Set to `true` in tests to run without a camera. It skips the real AVCapturePhotoOutput request, and a
    /// running session then counts as ready for photos although no camera is configured.
    var suppressCaptureForTesting = false

    // MARK: - Private

    private let photoOutput = AVCapturePhotoOutput()
    private var isCaptureInFlight = false
    private var stopAfterCapture = false
    private var wantsPhotos = false
    private var runningObservation: NSKeyValueObservation?
    private var captureGeneration = 0
    private var _activeHandler: PhotoCaptureHandler?
    /// Written on the session queue whenever the lens changes, and read on the main thread too.
    private(set) var captureDevice: AVCaptureDevice? {
        get { currentDevice.withLockUnchecked { $0 } }
        set { currentDevice.withLockUnchecked { $0 = newValue } }
    }
    private let currentDevice = OSAllocatedUnfairLock<AVCaptureDevice?>(uncheckedState: nil)
    private var closeUpDevice: AVCaptureDevice?
    private(set) var configuredCamera: AutoScanCamera?
    private var workAfterCapture: [() -> Void] = []
    /// True when the camera was stopped or paused after a start that still waits for a photo.
    private var isWaitingStartCancelled = false
    /// The last start, while its lens can't be opened. It reports back once a later try works.
    private var failedStart: ((CameraSessionManager) -> Void)?
    private var mountedPhotoAngle: CGFloat = 90
    private var maxPhotoDimensions = CMVideoDimensions(width: 0, height: 0)

    private static let capturePointOfInterest = CGPoint(x: 0.5, y: 0.5)
    private var focusPoint = CGPoint(x: 0.5, y: 0.5)
    private var focusSettlingState: FocusSettlingState?
    private var focusObservations: [NSKeyValueObservation] = []
    private var focusObservationGeneration = 0
    private static let captureSettlePollInterval: TimeInterval = 0.05
    private static let focusLogger = Logger(subsystem: "com.mtgscanner", category: "CameraFocus")

    // MARK: - Setup

    /// Configures the capture session.
    ///
    /// Must be called before `start()`. Safe to call from any queue. Another `camera` replaces the one in use,
    /// after a photo that is being taken.
    func configure(camera: AutoScanCamera = .standard) {
        sessionQueue.async { [weak self] in
            guard let self, self.needsSetup(for: camera) || !self.workAfterCapture.isEmpty else { return }
            self.afterCapture { $0.configureOnSessionQueue(camera: camera) }
        }
    }

    private func configureOnSessionQueue(camera: AutoScanCamera) {
        guard needsSetup(for: camera) else { return }
        configuredCamera = camera
        let device = makeBackCameraDevice(camera: camera)
        // Without a close-up lens, both modes use the main one.
        if let device, device == captureDevice { return }
        // Opened before the old lens is removed, so that a slow lens doesn't leave the session empty for longer.
        let input = device.flatMap { try? AVCaptureDeviceInput(device: $0) }
        session.beginConfiguration()
        // The old lens goes even if the new one can't be opened: its picture would be wrong for this mode.
        clearSession()
        defer {
            session.commitConfiguration()
            if let device = captureDevice {
                showWidestView(device)
                observeAdjustments(device)
                if !configureFocus(device, point: focusPoint) { print("[Camera] Could not configure continuous focus") }
                print("[Camera] \(camera.rawValue): \(device.deviceType.rawValue), " +
                      "minimum focus distance \(device.minimumFocusDistance) mm")
            }
        }

        session.sessionPreset = .hd1920x1080

        guard let device, let input, session.canAddInput(input) else {
            Self.focusLogger.error("Could not open the lens for \(camera.rawValue, privacy: .public)")
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: sessionQueue)

        guard session.canAddOutput(output) else { return }
        session.addOutput(output)

        guard session.canAddOutput(photoOutput) else { return }
        session.addOutput(photoOutput)

        if device.activeFormat.isHighPhotoQualitySupported {
            photoOutput.maxPhotoQualityPrioritization = .quality
        }

        usePhotoDimensions(of: device)
        mountedPhotoAngle = photoOutput.connection(with: .video)?.videoRotationAngle ?? mountedPhotoAngle
        captureDevice = device
    }

    /// A lens keeps the zoom it had when another one replaced it. Capture then restores the zoom it saved.
    private func showWidestView(_ device: AVCaptureDevice) {
        guard device.videoZoomFactor != 1, (try? device.lockForConfiguration()) != nil else { return }
        device.videoZoomFactor = 1
        device.unlockForConfiguration()
    }

    private func usePhotoDimensions(of device: AVCaptureDevice) {
        let sizes = AutoScanCamera.photoDimensions(
            from: device.activeFormat.supportedMaxPhotoDimensions, lens: device.deviceType
        )
        guard let largest = Self.largestPhotoDimensions(in: sizes) else { return }
        photoOutput.maxPhotoDimensions = largest
        maxPhotoDimensions = largest
    }

    /// Setup that failed is tried again.
    private func needsSetup(for camera: AutoScanCamera) -> Bool {
        camera != configuredCamera || captureDevice == nil
    }

    private func clearSession() {
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        captureDevice = nil
        zoomRampGeneration &+= 1
    }

    /// Runs `work` at once, or after the photo that is being taken. Must be called on the session queue.
    private func afterCapture(_ work: @escaping (CameraSessionManager) -> Void) {
        guard isCaptureInFlight else { return work(self) }
        workAfterCapture.append { [weak self] in if let self { work(self) } }
    }

    private func makeBackCameraDevice(camera: AutoScanCamera) -> AVCaptureDevice? {
        if camera == .automatic, closeUpDevice == nil { closeUpDevice = AutoScanCamera.closeUpDevice() }
        if camera.preferredDeviceType(closeUpAvailable: closeUpDevice != nil) == .builtInUltraWideCamera {
            return closeUpDevice
        }
        for deviceType in Self.preferredBackCameraTypes {
            if let device = AVCaptureDevice.default(deviceType, for: .video, position: .back) {
                return device
            }
        }
        return nil
    }

    static func largestPhotoDimensions(in dimensions: [CMVideoDimensions]) -> CMVideoDimensions? {
        dimensions.max { lhs, rhs in
            Int64(lhs.width) * Int64(lhs.height) < Int64(rhs.width) * Int64(rhs.height)
        }
    }

    // MARK: - Photo Capture

    /// Waits briefly for focus, then captures even if continuous adjustment is still active.
    /// Completion is delivered on the main queue, including cancellation and readiness failures.
    func captureFocusedPhoto(
        focusPoint: CGPoint?, previewAngle: CGFloat? = nil,
        completion: @escaping @Sendable (CameraCaptureResult) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.isSessionReady, !self.isCaptureInFlight else {
                let state = "configured=\(self.captureDevice != nil) " +
                    "wanted=\(self.wantsPhotos) running=\(self.session.isRunning) " +
                    "interrupted=\(self.session.isInterrupted) inFlight=\(self.isCaptureInFlight)"
                Self.focusLogger.error("Capture refused: \(state, privacy: .public)")
                DispatchQueue.main.async { completion(.failure(.unavailable)) }
                return
            }
            self.isCaptureInFlight = true
            self.captureGeneration &+= 1
            let handler = PhotoCaptureHandler(
                generation: self.captureGeneration,
                maxPhotoDimensions: self.maxPhotoDimensions,
                completion: completion,
                sessionQueue: self.sessionQueue,
                onDone: { [weak self] handler in self?.captureDidFinish(handler: handler) }
            )
            self._activeHandler = handler
            self.turnPhotos(to: Self.photoAngle(matching: previewAngle, mountedAngle: self.mountedPhotoAngle))
            self.captureWhenFocused(handler: handler, point: focusPoint ?? Self.capturePointOfInterest)
        }
    }

    /// Only clears manager-level in-flight state if `handler` is still the active one.
    /// Prevents a stale or cancelled handler from clobbering a newer capture's state.
    private func captureDidFinish(handler: PhotoCaptureHandler) {
        guard _activeHandler === handler else { return }
        isCaptureInFlight = false
        _activeHandler = nil
        if stopAfterCapture { stopSession() }
        let work = workAfterCapture
        workAfterCapture = []
        work.forEach { $0() }
    }

    /// Test-only accessor for queue-confined capture state.
    func activeHandlerForTesting() -> AnyObject? {
        dispatchPrecondition(condition: .onQueue(sessionQueue))
        return _activeHandler
    }

    /// Test-only accessor for queue-confined capture state.
    func isCaptureInFlightForTesting() -> Bool {
        dispatchPrecondition(condition: .onQueue(sessionQueue))
        return isCaptureInFlight
    }

    /// Test-only hook that exercises the same stale-handler guard used by AVFoundation callbacks.
    func finishCaptureForTesting(handler: AnyObject?) {
        dispatchPrecondition(condition: .onQueue(sessionQueue))
        guard let handler = handler as? PhotoCaptureHandler else { return }
        captureDidFinish(handler: handler)
    }

}

// MARK: - Photo angle

extension CameraSessionManager {
    /// Table photos match the preview. Station photos keep the angle fixed to the phone: it lies flat
    /// there, so neither the screen nor gravity says which way the card faces.
    static func photoAngle(matching previewAngle: CGFloat?, mountedAngle: CGFloat) -> CGFloat {
        previewAngle ?? mountedAngle
    }

    private func turnPhotos(to angle: CGFloat) {
        guard let connection = photoOutput.connection(with: .video),
              connection.videoRotationAngle != angle, connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }
}

extension CameraSessionManager {
    /// Runs on the session queue. Failed configuration leaves the target eligible for retry.
    func prepareFocus(at point: CGPoint, configure: () -> Bool) -> Bool {
        dispatchPrecondition(condition: .onQueue(sessionQueue))
        if focusSettlingState != nil, !CameraFocus.needsRetargeting(from: focusPoint, to: point) {
            return true
        }
        guard configure() else { return false }
        focusPoint = point
        focusSettlingState = FocusSettlingState(startedAt: ProcessInfo.processInfo.systemUptime)
        return true
    }

    func focus(on point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, !self.isCaptureInFlight, let device = self.captureDevice else { return }
            if !self.configureFocus(device, point: point) {
                print("[Camera] Could not retarget continuous focus")
            }
        }
    }
}

extension CameraSessionManager {
    /// iOS can take the camera away while the photo waits for focus.
    func issueCapture(handler: PhotoCaptureHandler) {
        guard session.isRunning else {
            Self.focusLogger.error("Capture \(handler.generation) failed: the camera stopped before the photo")
            handler.fail(.unavailable)
            return
        }
        guard !suppressCaptureForTesting else { return }
        handler.issueCapture(to: photoOutput)
    }
}

// MARK: - Focus helpers

private extension CameraSessionManager {

    func configureFocus(_ device: AVCaptureDevice, point: CGPoint) -> Bool {
        prepareFocus(at: point) {
            do {
                try device.lockForConfiguration()
            } catch {
                Self.focusLogger.error("Focus configuration failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
            defer { device.unlockForConfiguration() }
            configurePointsOfInterest(device, point: point)
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isAutoFocusRangeRestrictionSupported {
                device.autoFocusRangeRestriction = .near
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            return true
        }
    }

    func configurePointsOfInterest(_ device: AVCaptureDevice, point: CGPoint) {
        if device.isFocusPointOfInterestSupported {
            device.focusPointOfInterest = point
        }
        if device.isExposurePointOfInterestSupported {
            device.exposurePointOfInterest = point
        }
    }

    func captureWhenFocused(handler: PhotoCaptureHandler, point: CGPoint) {
        guard !suppressCaptureForTesting else { return }
        guard let device = captureDevice else {
            handler.fail(.unavailable)
            return
        }
        guard configureFocus(device, point: point) else {
            handler.fail(.focusConfigurationFailed)
            return
        }
        waitForFocus(
            handler: handler, deadline: ProcessInfo.processInfo.systemUptime + 0.5
        )
    }

    func observeAdjustments(_ device: AVCaptureDevice) {
        clearFocusWait()
        let generation = focusObservationGeneration
        focusObservations = [device.observe(\.isAdjustingFocus, options: [.new]) { [weak self] _, change in
            guard change.newValue == true else { return }
            self?.sessionQueue.async { [weak self] in
                guard let self, self.focusObservationGeneration == generation else { return }
                self.focusSettlingState?.recordAdjustment()
            }
        }]
    }

    func clearFocusWait() {
        focusObservationGeneration &+= 1
        focusObservations.removeAll()
        focusSettlingState = nil
    }

    func waitForFocus(handler: PhotoCaptureHandler, deadline: TimeInterval) {
        guard handler.generation == captureGeneration, _activeHandler === handler else { return }
        guard let device = captureDevice else {
            handler.fail(.unavailable)
            return
        }
        guard let decision = focusSettlingState?.evaluate(
            isAdjusting: device.isAdjustingFocus,
            at: ProcessInfo.processInfo.systemUptime, deadline: deadline
        ) else {
            Self.focusLogger.error("Capture \(handler.generation): missing prepared focus state")
            handler.fail(.focusConfigurationFailed)
            return
        }
        switch decision {
        case .settled:
            logFocusCapture(handler: handler, device: device, deadline: deadline, settled: true)
            issueCapture(handler: handler)
        case .captureAtDeadline:
            logFocusCapture(handler: handler, device: device, deadline: deadline, settled: false)
            issueCapture(handler: handler)
        case .waiting:
            sessionQueue.asyncAfter(deadline: .now() + Self.captureSettlePollInterval) { [weak self] in
                self?.waitForFocus(handler: handler, deadline: deadline)
            }
        }
    }

    func logFocusCapture(
        handler: PhotoCaptureHandler, device: AVCaptureDevice, deadline: TimeInterval, settled: Bool
    ) {
        let now = ProcessInfo.processInfo.systemUptime
        let wait = String(format: "%.3f", now - (deadline - 0.5))
        let age = String(format: "%.3f", now - (focusSettlingState?.startedAt ?? now))
        let details = "capture=\(handler.generation) wait=\(wait)s targetAge=\(age)s " +
            "point=(\(focusPoint.x),\(focusPoint.y)) lens=\(device.deviceType.rawValue) " +
            "lensPosition=\(device.lensPosition) focusMode=\(device.focusMode.rawValue) " +
            "adjustingFocus=\(device.isAdjustingFocus) adjustingExposure=\(device.isAdjustingExposure)"
        if settled {
            Self.focusLogger.notice("Focus settled: \(details, privacy: .public)")
        } else {
            Self.focusLogger.warning("Focus deadline fallback: \(details, privacy: .public)")
        }
    }

    func recordFocusReadiness() {
        guard let device = captureDevice else { return }
        focusSettlingState?.record(
            isAdjusting: device.isAdjustingFocus,
            at: ProcessInfo.processInfo.systemUptime
        )
    }
}

// MARK: - Exposure

extension CameraSessionManager {

    /// Sets the exposure bias (EV offset) on the capture device.
    ///
    /// A positive value brightens the image; negative darkens it.
    /// The device clamps the value to its supported range automatically.
    /// Dispatches to the session queue and is safe to call from any thread.
    func setExposureBias(_ bias: Float) {
        sessionQueue.async { [weak self] in
            guard
                let self,
                let device = self.captureDevice,
                device.isExposureModeSupported(.custom) || device.isExposureModeSupported(.continuousAutoExposure)
            else { return }
            guard (try? device.lockForConfiguration()) != nil else { return }
            let clamped = max(device.minExposureTargetBias, min(device.maxExposureTargetBias, bias))
            device.setExposureTargetBias(clamped)
            device.unlockForConfiguration()
        }
    }
}

// MARK: - Lifecycle

extension CameraSessionManager {

    func setFrameHandler(owner: UUID, handler: @escaping @Sendable (CMSampleBuffer) -> Void) {
        sessionQueue.async { [self] in
            activeFrameOwner = owner
            onFrame = handler
        }
    }

    /// - Parameter camera: The one the visible screen uses. If it isn't the one in use, the session waits for that
    ///   screen's start, because the old lens would only show a wrong picture for a moment.
    func setCaptureVisible(_ visible: Bool, camera: AutoScanCamera? = nil) {
        sessionQueue.async { [self] in
            captureVisible = visible
            isWaitingStartCancelled = !visible
            guard visible else { return pauseOnSessionQueue() }
            retryFailedStart(camera: camera)
            if captureDevice != nil, camera == nil || camera == configuredCamera { resumeSession() }
        }
    }

    private func retryFailedStart(camera: AutoScanCamera?) {
        guard let start = failedStart, let camera = camera ?? configuredCamera else { return }
        configureOnSessionQueue(camera: camera)
        start(self)
    }

    private var hasCamera: Bool { captureDevice != nil || suppressCaptureForTesting }

    func start() { start(owner: nil, onStarted: {}) }

    /// - Parameter onStarted: Called once a lens is in use. If it can't be opened, that is after a later try works.
    func start(owner: UUID?, onStarted: @escaping @MainActor @Sendable () -> Void) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.isWaitingStartCancelled = false
            self.failedStart = nil
            let resume = { (manager: CameraSessionManager) in
                manager.resume(owner: owner, onStarted: onStarted)
            }
            // Another camera is waiting for the photo to finish, and this start is for that one.
            if self.workAfterCapture.isEmpty { resume(self) } else { self.afterCapture(resume) }
        }
    }

    private func resume(owner: UUID?, onStarted: @escaping @MainActor @Sendable () -> Void) {
        failedStart = nil
        guard ownsCamera(owner) else { return }
        if !isWaitingStartCancelled { resumeSession() }
        guard hasCamera else {
            failedStart = { $0.resume(owner: owner, onStarted: onStarted) }
            return
        }
        Task { @MainActor in onStarted() }
    }

    private func resumeSession() {
        stopAfterCapture = false
        if !session.isRunning { session.startRunning() }
        wantsPhotos = true
        updateReadiness()
        if focusSettlingState == nil, let device = captureDevice {
            observeAdjustments(device)
            if !configureFocus(device, point: focusPoint) { print("[Camera] Could not restore continuous focus") }
        }
    }

    /// Calls back on the main actor after everything that was asked of the camera before.
    func afterPendingChanges(_ work: @escaping @MainActor @Sendable () -> Void) {
        sessionQueue.async { Task { @MainActor in work() } }
    }

    /// iOS can return the camera after `startRunning()` has come back, such as when the app reopens.
    private func observeRunning() {
        runningObservation = session.observe(\.isRunning) { [weak self] _, _ in
            self?.sessionQueue.async { [weak self] in self?.updateReadiness() }
        }
    }

    private func updateReadiness() {
        guard wantsPhotos else { return }
        isSessionReady = session.isRunning && hasCamera
    }

    private func refusePhotos() {
        wantsPhotos = false
        isSessionReady = false
    }

    func shutDown(owner: UUID? = nil) {
        sessionQueue.async { [self] in
            guard ownsCamera(owner) else { return }
            onFrame = nil
            onPixelBuffer = nil
            if owner == nil { stopOnSessionQueue() } else { pauseOnSessionQueue() }
        }
    }

    /// Rejects new photos immediately, then stops after the accepted photo finishes.
    func pauseForNavigation(owner: UUID? = nil) {
        sessionQueue.async { [self] in
            guard ownsCamera(owner) else { return }
            pauseOnSessionQueue()
        }
    }

    private func pauseOnSessionQueue() {
        isWaitingStartCancelled = true
        stopAfterCapture = !captureVisible
        refusePhotos()
        if !captureVisible && !isCaptureInFlight { stopSession() }
    }

    func ownsCamera(_ owner: UUID?) -> Bool {
        dispatchPrecondition(condition: .onQueue(sessionQueue))
        return owner == nil || activeFrameOwner == owner
    }

    func stop() {
        sessionQueue.async { [self] in stopOnSessionQueue() }
    }

    private func stopOnSessionQueue() {
        isWaitingStartCancelled = true
        stopAfterCapture = false
        refusePhotos()
        if isCaptureInFlight {
            captureGeneration &+= 1
            _activeHandler?.cancel()
            _activeHandler = nil
            isCaptureInFlight = false
        }
        stopSession()
    }

    private func stopSession() {
        stopAfterCapture = false
        refusePhotos()
        clearFocusWait()
        // Also when it isn't running: iOS keeps a start request while it withholds the camera, and would start it later.
        session.stopRunning()
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension CameraSessionManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        recordFocusReadiness()
        onFrame?(sampleBuffer)
        if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
            onPixelBuffer?(pixelBuffer, sampleBuffer.presentationTimeStamp)
        }
    }
}
