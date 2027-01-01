import AVFoundation
import UIKit

/// UIViewController that hosts the camera preview and card detection overlays.
///
/// Layer hierarchy:
/// ```
/// view.layer
///   ├─ previewLayer  (AVCaptureVideoPreviewLayer — camera feed)
///   └─ detectionLayer (CALayer — overlay container, same frame as previewLayer)
/// ```
///
/// Wiring:
/// - `sessionManager.onFrame` → `engine.processFrame`
/// - `engine.onDetection` → `renderer.update` (dispatched to main by the engine)
final class CameraViewController: UIViewController {

    // MARK: - Public

    /// Called on the main thread whenever the detected card list changes.
    var onDetectedCardsChanged: (([DetectedCard]) -> Void)?
    /// Called on the main thread whenever the zoom factor changes.
    var onZoomFactorChanged: ((CGFloat) -> Void)?
    /// Called on the session queue for every camera frame when in Auto Scan mode.
    ///
    /// Used by `AutoScanViewModel` to feed frames into `CardPresenceTracker`.
    /// Set to `nil` when not in Auto Scan mode to avoid unnecessary overhead.
    var onAutoScanFrame: (@Sendable (CMSampleBuffer) -> Void)?

    var shouldChangeZoom: ((CGFloat) -> Bool)?
    private(set) var appliedZoom: CGFloat = 1
    // Device boundary injection allows hosted controls to exercise the real zoom path.
    var zoomDevice: CameraZoomDevice?

    /// Takes effect when the preview appears.
    var camera: AutoScanCamera = .standard
    /// False from when the preview appears until its lens runs. The owner may still have a zoom to restore.
    var onCameraReadyChanged: ((Bool) -> Void)?
    private(set) var previewAngle: CGFloat = 90
    lazy var makePreviewAngleSource: (CALayer) -> PreviewAngleSource? = { [sessionManager] layer in
        sessionManager.captureDevice.map { AVCaptureDevice.RotationCoordinator(device: $0, previewLayer: layer) }
    }

    // MARK: - Private

    private let sessionManager: CameraSessionManager
    private let frameOwner: UUID
    private let startSession: (@escaping @MainActor @Sendable () -> Void) -> Void
    private let engine = CardDetectionEngine()
    private var renderer: DetectionOverlayRenderer?
    private var isVisible = false
    /// False until the session runs with this controller's camera; until then its zoom can be another camera's.
    private var isCameraReady = false
    private var desiredTorchLevel: Float = 0
    private var desiredExposureBias: Float = 0

    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var previewObservation: NSKeyValueObservation?
    private var angleSource: PreviewAngleSource?
    private var angleObservation: NSKeyValueObservation?
    private let detectionLayer = CALayer()
    private var zoomFactorAtGestureStart: CGFloat = 1.0
    private var zoomGeneration = 0
    private var pinchInProgress = false
    private(set) var isZoomMoving = false
    var willChangeZoom: ((CGFloat) -> Bool)?
    /// A pinch while the lens changes would start from the wrong zoom.
    var allowsPinch: (() -> Bool)?
    var onZoomMotionChanged: ((Bool) -> Void)?
    var onZoomFailure: ((CGFloat) -> Void)?
    var onZoomPresetChanged: ((CGFloat?) -> Void)?
    private var presetZoom: CGFloat? {
        didSet { if presetZoom != oldValue { onZoomPresetChanged?(presetZoom) } }
    }
    private let configureTorch: (Float) -> Void
    private let configureExposure: (Float) -> Void
    private var zoomDestination: CGFloat = 1
    var scheduleZoomFrame: (@escaping @MainActor @Sendable () -> Void) -> Void = { work in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016, execute: work)
    }

    init(sessionManager: CameraSessionManager = CameraSessionManager(),
         configureTorch: ((Float) -> Void)? = nil, configureExposure: ((Float) -> Void)? = nil,
         startSession: ((@escaping @MainActor @Sendable () -> Void) -> Void)? = nil) {
        let owner = UUID()
        frameOwner = owner
        self.startSession = startSession ?? { sessionManager.start(owner: owner, onStarted: $0) }
        self.sessionManager = sessionManager
        self.configureTorch = configureTorch ?? sessionManager.setTorchLevel
        self.configureExposure = configureExposure ?? sessionManager.setExposureBias
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        let manager = CameraSessionManager()
        let owner = UUID()
        frameOwner = owner
        startSession = { manager.start(owner: owner, onStarted: $0) }
        sessionManager = manager
        configureTorch = manager.setTorchLevel
        configureExposure = manager.setExposureBias
        super.init(coder: coder)
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupPreviewLayer()
        setupDetectionLayer()
        setupPinchGesture()
        wireComponents()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard let previewLayer else { return }
        view.layer.insertSublayer(previewLayer, at: 0)
        previewLayer.frame = view.bounds
        reportPreviewState()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        startCamera()
    }

    private func startCamera() {
        isCameraReady = false
        onCameraReadyChanged?(false)
        sessionManager.configure(camera: camera)
        let engine = engine
        let autoScanFrame = onAutoScanFrame
        sessionManager.setFrameHandler(owner: frameOwner) { buffer in
            engine.processFrame(buffer)
            autoScanFrame?(buffer)
        }
        startSession { [weak self] in
            guard let self, self.isVisible else { return }
            self.isCameraReady = true
            self.followCameraAngle()
            self.applyTorchLevel(self.desiredTorchLevel)
            self.configureExposure(self.desiredExposureBias)
            self.synchronizeZoom()
            self.reportReadyAfterZoom()
        }
    }

    /// Reports after the zoom that was just set is in place.
    func reportReadyAfterZoom() {
        sessionManager.afterPendingChanges { [weak self] in
            guard let self, self.isCameraReady else { return }
            self.onCameraReadyChanged?(true)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isVisible = false
        isCameraReady = false
        stopFollowingCameraAngle()
        cancelZoom()
        sessionManager.setTorchLevel(0)
        sessionManager.pauseForNavigation(owner: frameOwner)
        renderer?.clear()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if previewLayer?.superlayer === view.layer {
            previewLayer?.frame = view.bounds
            if let angleSource { applyPreviewAngle(angleSource.previewAngle) }
        }
        detectionLayer.frame = view.bounds
    }

    // MARK: - Orientation

    /// Follows the camera's own angle, so the preview stays upright folded, unfolded and rotated.
    ///
    /// The data output connection is NOT rotated — pixel buffers are always delivered
    /// in the native landscape orientation for Vision processing.
    private func followCameraAngle() {
        angleObservation = nil
        guard let previewLayer, let source = makePreviewAngleSource(previewLayer) else { return }
        angleSource = source
        angleObservation = source.observePreviewAngle { [weak self] angle in self?.applyPreviewAngle(angle) }
        applyPreviewAngle(source.previewAngle)
    }

    private func stopFollowingCameraAngle() {
        angleObservation = nil
        angleSource = nil
    }

    private func applyPreviewAngle(_ angle: CGFloat) {
        guard let previewLayer, previewLayer.superlayer === view.layer else { return }
        previewAngle = angle
        engine.updateIsLandscape(Self.isSensorLevel(atPreviewAngle: angle))
        guard let connection = previewLayer.connection,
              connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    /// Whether an upright card also stands upright in the unrotated sensor picture.
    static func isSensorLevel(atPreviewAngle angle: CGFloat) -> Bool {
        angle.truncatingRemainder(dividingBy: 180) == 0
    }

    // MARK: - Public API

    func updateDetectionMode(_ mode: DetectionMode) {
        engine.updateDetectionMode(mode)
        if mode == .auto {
            renderer?.clear()
        }
    }

    /// - Parameter matchesPreview: Turns the photo like the preview. Otherwise it stays fixed to the phone.
    func captureFocusedPhoto(
        focusPoint: CGPoint?, matchesPreview: Bool = false,
        completion: @escaping @Sendable (CameraCaptureResult) -> Void
    ) {
        sessionManager.captureFocusedPhoto(
            focusPoint: focusPoint, previewAngle: matchesPreview ? previewAngle : nil, completion: completion
        )
    }

    func focus(on point: CGPoint) {
        sessionManager.focus(on: point)
    }

    func shutDown() {
        cancelZoom()
        onAutoScanFrame = nil
        sessionManager.shutDown(owner: frameOwner)
    }

    // MARK: - Torch

    /// Sets the torch brightness. Level 0 turns the torch off; 0.1–1.0 turns it on at that brightness.
    func setTorchLevel(_ level: Float) {
        guard desiredTorchLevel != level else { return }
        desiredTorchLevel = level
        guard isVisible else { return }
        applyTorchLevel(level)
    }

    private func applyTorchLevel(_ level: Float) {
        configureTorch(level)
    }

    // MARK: - Exposure

    /// Sets the exposure bias (EV offset). Positive = brighter, negative = darker.
    func setExposureBias(_ bias: Float) {
        guard desiredExposureBias != bias else { return }
        desiredExposureBias = bias
        guard isVisible else { return }
        configureExposure(bias)
    }

    // MARK: - Setup

    private func setupPreviewLayer() {
        let layer = sessionManager.previewLayer
        layer.videoGravity = .resizeAspectFill
        previewLayer = layer
        view.backgroundColor = .black
#if DEBUG
        if Self.livePreviewTestEnabled {
            view.isAccessibilityElement = true
            view.accessibilityIdentifier = "camera-live-preview"
            view.accessibilityLabel = "Camera preview"
        }
#endif
        previewObservation = layer.observe(\.isPreviewing, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.reportPreviewState() }
        }
    }

    private func reportPreviewState() {
        guard let previewLayer, previewLayer.superlayer === view.layer else { return }
#if DEBUG
        if Self.livePreviewTestEnabled {
            view.accessibilityValue = previewLayer.isPreviewing ? "Live" : "Waiting"
        }
#endif
    }

#if DEBUG
    static var livePreviewTestEnabled: Bool { ProcessInfo.processInfo.arguments.contains("-UI_TEST_LIVE_CAMERA") }
#endif

    private func setupDetectionLayer() {
        detectionLayer.frame = view.bounds
        view.layer.addSublayer(detectionLayer)
        renderer = DetectionOverlayRenderer(detectionLayer: detectionLayer)
    }

    private func wireComponents() {
        engine.onDetection = { [weak self] cards in
            guard let self, !self.isZoomMoving, let previewLayer = self.previewLayer else { return }
            // Only show green detection overlay in scan mode, not auto mode (which uses YOLO)
            if self.engine.currentDetectionMode == .scan {
                self.renderer?.update(detections: cards, previewLayer: previewLayer)
            }
            self.onDetectedCardsChanged?(cards)
        }
    }
}

// MARK: - Zoom

extension CameraViewController {
    func setZoom(_ factor: CGFloat, animated: Bool = false) {
        guard let device = zoomDevice ?? CameraZoomDevice(sessionManager, owner: frameOwner) else {
            onZoomFailure?(factor)
            return
        }
        appliedZoom = device.currentFactor?() ?? appliedZoom
        let destination = Self.clampedZoom(start: factor, scale: 1, max: min(5, device.maximum))
        guard shouldChangeZoom?(destination) ?? true else { return }
        zoomGeneration &+= 1
        let generation = zoomGeneration
        zoomDestination = destination
        guard destination != appliedZoom else {
            cancelDeviceZoom(device, generation: generation)
            setZoomMoving(false)
            onZoomFactorChanged?(appliedZoom)
            return
        }
        presetZoom = animated ? destination : nil
        if animated, let ramp = device.ramp {
            startNativeZoom(destination, ramp: ramp, generation: generation)
        } else if animated {
            advanceZoom(start: appliedZoom, destination: destination,
                        startedAt: ProcessInfo.processInfo.systemUptime - 0.016, device: device, generation: generation)
        } else {
            applyZoom(destination, device: device, generation: generation) { [weak self] in
                if self?.pinchInProgress == false { self?.setZoomMoving(false) }
            }
        }
    }

    func synchronizeZoom() {
        guard zoomDevice != nil || isCameraReady,
              let device = zoomDevice ?? CameraZoomDevice(sessionManager, owner: frameOwner) else { return }
        appliedZoom = device.currentFactor?() ?? appliedZoom
        onZoomFactorChanged?(appliedZoom)
    }

    private func authorizeZoom(_ value: CGFloat, generation: Int) -> Bool {
        guard generation == zoomGeneration, shouldChangeZoom?(value) ?? true,
              willChangeZoom?(value) ?? true else { return false }
        setZoomMoving(true)
        return true
    }

    private func startNativeZoom(_ destination: CGFloat, ramp: CameraZoomDevice.Ramp, generation: Int) {
        ramp(destination, { [weak self] in self?.authorizeZoom(destination, generation: generation) ?? false },
             { [weak self] factor in
                 guard let self, generation == self.zoomGeneration else { return }
                 self.appliedZoom = factor
                 self.onZoomFactorChanged?(factor)
             }, { [weak self] success in
                 guard let self, generation == self.zoomGeneration else { return }
                 if success { self.setZoomMoving(false) } else {
                     self.cancelZoom()
                     self.onZoomFailure?(destination)
                 }
             })
    }

    private func cancelDeviceZoom(_ device: CameraZoomDevice, generation: Int) {
        device.cancel? { [weak self] factor in
            guard let self, generation == self.zoomGeneration else { return }
            self.appliedZoom = factor
            self.onZoomFactorChanged?(factor)
        }
    }

    private func advanceZoom(
        start: CGFloat, destination: CGFloat, startedAt: TimeInterval, device: CameraZoomDevice, generation: Int
    ) {
        guard generation == zoomGeneration else { return }
        let progress = CGFloat(min(1, (ProcessInfo.processInfo.systemUptime - startedAt) / 0.25))
        let eased = progress * progress * (3 - 2 * progress)
        let value = progress == 1 ? destination : start + (destination - start) * eased
        applyZoom(value, device: device, generation: generation) { [weak self] in
            guard let self, generation == self.zoomGeneration else { return }
            guard progress < 1 else { self.setZoomMoving(false); return }
            self.scheduleZoomFrame { [weak self] in
                self?.advanceZoom(start: start, destination: destination, startedAt: startedAt,
                                  device: device, generation: generation)
            }
        }
    }

    private func applyZoom(
        _ value: CGFloat, device: CameraZoomDevice, generation: Int, completion: @escaping () -> Void
    ) {
        device.change(value, { [weak self] in
            self?.authorizeZoom(value, generation: generation) ?? false
        }, { [weak self] success in
            guard let self, generation == self.zoomGeneration else { return }
            guard success else {
                self.cancelZoom()
                self.onZoomFailure?(self.zoomDestination)
                return
            }
            self.appliedZoom = value
            self.onZoomFactorChanged?(value)
            completion()
        })
    }

    func cancelZoom() {
        zoomGeneration &+= 1
        pinchInProgress = false
        if let device = zoomDevice ?? CameraZoomDevice(sessionManager, owner: frameOwner) {
            cancelDeviceZoom(device, generation: zoomGeneration)
        }
        setZoomMoving(false)
    }

    private func setZoomMoving(_ moving: Bool) {
        if !moving { presetZoom = nil }
        guard isZoomMoving != moving else { return }
        isZoomMoving = moving
        onZoomMotionChanged?(moving)
    }

    func beginPinch() {
        cancelZoom()
        pinchInProgress = true
        synchronizeZoom()
        zoomFactorAtGestureStart = appliedZoom
    }

    func endPinch() {
        pinchInProgress = false
        setZoomMoving(false)
    }

    func applyPinch(scale: CGFloat) { setZoom(zoomFactorAtGestureStart * scale) }

    private func setupPinchGesture() {
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:))))
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            if allowsPinch?() ?? true { return beginPinch() }
            // Cancels this pinch, so that it doesn't take over once the lens is ready.
            gesture.isEnabled = false
            gesture.isEnabled = true
        case .changed: applyPinch(scale: gesture.scale)
        case .ended, .cancelled, .failed: endPinch()
        default: break
        }
    }

    nonisolated static func clampedZoom(start: CGFloat, scale: CGFloat, max maxFactor: CGFloat) -> CGFloat {
        Swift.max(1, Swift.min(maxFactor, start * scale))
    }
}
