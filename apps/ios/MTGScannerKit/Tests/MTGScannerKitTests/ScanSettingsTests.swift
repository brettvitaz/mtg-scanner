import XCTest
@testable import MTGScannerKit

final class ScanSettingsTests: XCTestCase {

    private let autoScanDelayKey = "auto_scan_capture_delay"
    private let autoScanConfidenceKey = "auto_scan_confidence_threshold"
    private let oldQuickScanDelayKey = "quick_scan_capture_delay"
    private let oldQuickScanConfidenceKey = "quick_scan_confidence_threshold"
#if DEBUG
    private let debugSaveRawCapturesKey = "debug_save_raw_captures_to_photo_library"
#endif

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: autoScanDelayKey)
        UserDefaults.standard.removeObject(forKey: autoScanConfidenceKey)
        UserDefaults.standard.removeObject(forKey: oldQuickScanDelayKey)
        UserDefaults.standard.removeObject(forKey: oldQuickScanConfidenceKey)
#if DEBUG
        UserDefaults.standard.removeObject(forKey: debugSaveRawCapturesKey)
#endif
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: autoScanDelayKey)
        UserDefaults.standard.removeObject(forKey: autoScanConfidenceKey)
        UserDefaults.standard.removeObject(forKey: oldQuickScanDelayKey)
        UserDefaults.standard.removeObject(forKey: oldQuickScanConfidenceKey)
#if DEBUG
        UserDefaults.standard.removeObject(forKey: debugSaveRawCapturesKey)
#endif
        super.tearDown()
    }

    @MainActor
    func testAutoScanCaptureDelayClampsStoredValueIntoSupportedRange() {
        UserDefaults.standard.set(8.0, forKey: autoScanDelayKey)
        let model = AppModel()
        XCTAssertEqual(model.autoScanCaptureDelay, 5.0, accuracy: 0.001)
    }

    @MainActor
    func testAutoScanConfidenceClampsStoredValueIntoSupportedRange() {
        UserDefaults.standard.set(0.1, forKey: autoScanConfidenceKey)
        let model = AppModel()
        XCTAssertEqual(model.autoScanConfidenceThreshold, 0.3, accuracy: 0.001)
    }

    @MainActor
    func testOldQuickScanKeysAreIgnored() {
        UserDefaults.standard.set(5.0, forKey: oldQuickScanDelayKey)
        UserDefaults.standard.set(0.9, forKey: oldQuickScanConfidenceKey)
        let model = AppModel()
        XCTAssertEqual(model.autoScanCaptureDelay, 2.0, accuracy: 0.001)
        XCTAssertEqual(model.autoScanConfidenceThreshold, 0.5, accuracy: 0.001)
    }

#if DEBUG
    // MARK: - Raw capture debug saving

    @MainActor
    func testDebugSaveRawCapturesDefaultIsFalse() {
        let model = AppModel()
        XCTAssertFalse(model.debugSaveRawCapturesToPhotoLibrary)
    }

    @MainActor
    func testDebugSaveRawCapturesPersistsToUserDefaults() {
        let model = AppModel()
        model.debugSaveRawCapturesToPhotoLibrary = true

        let stored = UserDefaults.standard.object(forKey: debugSaveRawCapturesKey) as? Bool
        XCTAssertEqual(stored, true)
    }

    @MainActor
    func testDebugSaveRawCapturesLoadsPersistedValue() {
        UserDefaults.standard.set(true, forKey: debugSaveRawCapturesKey)
        let model = AppModel()
        XCTAssertTrue(model.debugSaveRawCapturesToPhotoLibrary)
    }
#endif
}
