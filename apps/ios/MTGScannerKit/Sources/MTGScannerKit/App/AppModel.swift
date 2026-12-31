import Foundation
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
@Observable
public final class AppModel {
    var latestResult: RecognitionResult = .sample
    var corrections: [UUID: CardCorrection] = [:]

    /// SwiftData model context, set after app launch.
    public var modelContext: ModelContext?
    var apiBaseURL: String {
        didSet { persistAPIBaseURL() }
    }
    var showRecognitionNotifications: Bool {
        didSet { preferences.set(showRecognitionNotifications, forKey: "show_recognition_notifications") }
    }
    var onDeviceCropEnabled: Bool {
        didSet { persistOnDeviceCrop() }
    }
    /// Whether lists sent to Card Kingdom may carry printings. When off, they carry names and quantities.
    var sendsExactPrintings: Bool {
        didSet {
            preferences.set(sendsExactPrintings, forKey: sendsExactPrintingsKey)
            // An earlier "Card name" choice would keep sending names after the setting is turned on.
            if sendsExactPrintings, !oldValue {
                preferences.removeObject(forKey: CardKingdomListFormat.preferenceKey)
            }
        }
    }
#if DEBUG
    var debugOfflineStationRecognition: Bool {
        didSet { preferences.set(debugOfflineStationRecognition, forKey: debugOfflineStationRecognitionKey) }
    }
    var debugSaveRawCapturesToPhotoLibrary: Bool {
        didSet { preferences.set(debugSaveRawCapturesToPhotoLibrary, forKey: debugSaveRawCapturesKey) }
    }
#endif
    var autoScanCaptureDelay: Double {
        didSet { preferences.set(autoScanCaptureDelay, forKey: autoScanCaptureDelayKey) }
    }
    var autoScanConfidenceThreshold: Double {
        didSet { preferences.set(autoScanConfidenceThreshold, forKey: autoScanConfidenceKey) }
    }
    var maxConcurrentUploads: Int {
        didSet { preferences.set(maxConcurrentUploads, forKey: maxConcurrentUploadsKey) }
    }
    var motionBurstPreset: MotionBurstPreset {
        didSet { preferences.set(motionBurstPreset.rawValue, forKey: motionBurstPresetKey) }
    }
    var motionBurstMotionThreshold: Double {
        didSet { preferences.set(motionBurstMotionThreshold, forKey: motionBurstMotionThresholdKey) }
    }
    var motionBurstMinPeakThreshold: Double {
        didSet { preferences.set(motionBurstMinPeakThreshold, forKey: motionBurstMinPeakThresholdKey) }
    }
    var exposureBias: Double {
        didSet { preferences.set(exposureBias, forKey: exposureBiasKey) }
    }
    var isRecognizing = false
    var statusMessage = "Point camera at cards to scan."
    var lastUploadedFilename: String?
    /// Crops detected during the last capture, for display in the preview.
    var lastDetectedCrops: [UIImage] = []
    var shouldShowResults = false
    private(set) var selectedTab = AppTab.table
    private(set) var newlyScannedCardCount = 0
    /// Navigation path for the Results tab — reset to dismiss detail views.
    var resultsNavigationPath = NavigationPath()
    /// When true, shows a connection-unavailable alert.
    var showConnectionAlert = false
    var connectionAlertMessage = ""
    let deleteUndo = CardDeleteUndoStore()

    /// Torch level to restore when returning to scan view (same session only, not persisted)
    var lastTorchLevel: Float = 0

    let feedbackUploader: RecognitionFeedbackUploader
    private let apiClient = APIClient()
    private let cropService = CardCropService()
    private let correctionsStoreKey = "card_corrections"
    private let apiBaseURLStoreKey = "api_base_url"
    private let onDeviceCropStoreKey = "on_device_crop_enabled"
    private let sendsExactPrintingsKey = "card_kingdom_send_exact_printings"
#if DEBUG
    private let debugOfflineStationRecognitionKey = "debug_offline_station_recognition"
    private let debugSaveRawCapturesKey = "debug_save_raw_captures_to_photo_library"
#endif
    private let autoScanCaptureDelayKey = "auto_scan_capture_delay"
    private let autoScanConfidenceKey = "auto_scan_confidence_threshold"
    private let maxConcurrentUploadsKey = "max_concurrent_uploads"
    private let motionBurstPresetKey = "motion_burst_preset"
    private let motionBurstMotionThresholdKey = "motion_burst_motion_threshold"
    private let motionBurstMinPeakThresholdKey = "motion_burst_min_peak_threshold"
    private let exposureBiasKey = "exposure_bias"

    private let preferences: UserDefaults

    private let priceStore: CardKingdomPriceStore?
    /// When Card Kingdom made the price list in use. Nil when prices come from the server.
    private(set) var pricesUpdatedAt: Date?
    /// Changes when a new price list arrives, so open screens know to refresh.
    private(set) var priceListInstallCount = 0

    /// Tests and previews leave `downloadsPrices` off, so they never reach Card Kingdom's site.
    public convenience init(preferences: UserDefaults = .standard, downloadsPrices: Bool = false) {
        self.init(
            feedbackUploader: RecognitionFeedbackUploader(), preferences: preferences,
            priceStore: downloadsPrices ? CardKingdomPriceStore() : nil
        )
    }

    init(
        feedbackUploader: RecognitionFeedbackUploader, preferences: UserDefaults = .standard,
        priceStore: CardKingdomPriceStore? = nil
    ) {
        self.priceStore = priceStore
        self.feedbackUploader = feedbackUploader
        self.preferences = preferences
        self.showRecognitionNotifications =
            preferences.object(forKey: "show_recognition_notifications") as? Bool ?? true
        self.apiBaseURL = preferences.string(forKey: apiBaseURLStoreKey) ?? AppConfig.defaultAPIBaseURL
        self.onDeviceCropEnabled = preferences.object(forKey: onDeviceCropStoreKey) as? Bool ?? true
        self.sendsExactPrintings = preferences.bool(forKey: sendsExactPrintingsKey)
#if DEBUG
        self.debugOfflineStationRecognition = preferences.bool(forKey: debugOfflineStationRecognitionKey)
        self.debugSaveRawCapturesToPhotoLibrary =
            preferences.object(forKey: debugSaveRawCapturesKey) as? Bool ?? false
#endif
        let storedDelay = preferences.double(forKey: autoScanCaptureDelayKey)
        self.autoScanCaptureDelay = Self.clampAutoScanCaptureDelay(storedDelay)
        let storedConf = preferences.double(forKey: autoScanConfidenceKey)
        self.autoScanConfidenceThreshold = Self.clampAutoScanConfidence(storedConf)
        let storedConcurrent = preferences.integer(forKey: maxConcurrentUploadsKey)
        self.maxConcurrentUploads = Self.clampMaxConcurrentUploads(storedConcurrent)
        let storedPreset = preferences.string(forKey: motionBurstPresetKey)
        self.motionBurstPreset = MotionBurstPreset(rawValue: storedPreset ?? "") ?? .balanced
        let storedMotionThreshold = preferences.double(forKey: motionBurstMotionThresholdKey)
        self.motionBurstMotionThreshold = Self.clampMotionBurstMotionThreshold(
            storedMotionThreshold > 0 ? storedMotionThreshold : 0.015
        )
        let storedMinPeak = preferences.double(forKey: motionBurstMinPeakThresholdKey)
        self.motionBurstMinPeakThreshold = Self.clampMotionBurstMinPeakThreshold(
            storedMinPeak > 0 ? storedMinPeak : 0.05
        )
        let storedBias = preferences.object(forKey: exposureBiasKey) as? Double
        self.exposureBias = storedBias ?? 0.0
        loadCorrections()
    }

    public func retryRecognitionFeedback() async {
        guard let modelContext else { return }
        await feedbackUploader.retry(context: modelContext)
    }

    // MARK: - Results badge

    var resultsBadgeText: String? {
        guard newlyScannedCardCount > 0 else { return nil }
        return newlyScannedCardCount > 99 ? "99+" : String(newlyScannedCardCount)
    }

    var resultsBadgeAccessibilityValue: String {
        guard newlyScannedCardCount > 0 else { return "" }
        return newlyScannedCardCount == 1 ? "1 newly scanned card" : "\(newlyScannedCardCount) newly scanned cards"
    }

    func recordScannedCard() {
        guard selectedTab != .results else { return }
        newlyScannedCardCount += 1
    }

    func selectTab(_ tab: AppTab) {
        selectedTab = tab
        if tab == .results { newlyScannedCardCount = 0 }
    }

    // MARK: - Recognition entry points

    /// Recognise cards in a single image (camera capture or photo library).
    ///
    /// Flow:
    /// 1. Run on-device crop detection.
    /// 2. If ≥1 usable crop found → upload to batch endpoint.
    /// 3. Otherwise → fall back to single-image endpoint.
    func recognizeImage(data: Data, filename: String, contentType: String) async {
        guard let uiImage = UIImage(data: data) else {
            statusMessage = "Could not decode image for detection."
            return
        }
        let supportedContentTypes = UTType(mimeType: contentType).map { [$0] } ?? []
        guard let payload = RecognitionImagePayload.importedPhoto(
            data: data,
            image: uiImage,
            supportedContentTypes: supportedContentTypes
        ) else {
            statusMessage = "Failed to prepare image for upload."
            return
        }
        await recognizeImage(payload: payload, filename: filename)
    }

    /// Recognise cards from a UIImage directly (avoids Data round-trip for camera captures).
    ///
    /// When `onDeviceCropEnabled` is true, runs on-device detection first and uploads
    /// crops to the batch endpoint. When false, sends the full image to the single-image endpoint.
    func recognizeImage(image: UIImage, filename: String) async {
        guard let payload = RecognitionImagePayload.generatedJPEG(from: image) else {
            statusMessage = "Failed to encode image."
            return
        }
        await recognizeImage(payload: payload, filename: filename)
    }

    private func recognizeImage(payload: RecognitionImagePayload, filename: String) async {
        resultsNavigationPath = NavigationPath()

        do {
            try await apiClient.checkHealth(baseURL: apiBaseURL)
        } catch {
            connectionAlertMessage = "Cannot reach the server at \(apiBaseURL). Check your connection and API settings."
            showConnectionAlert = true
            return
        }

        isRecognizing = true
        lastDetectedCrops = []
        lastUploadedFilename = filename

        if onDeviceCropEnabled {
            statusMessage = "Detecting cards…"
            let cropResult = await cropService.detectAndCrop(image: payload.displayImage)
            lastDetectedCrops = cropResult.crops
            if !cropResult.crops.isEmpty {
                await recognizeViaBatch(crops: cropResult.crops, baseFilename: filename)
            } else {
                await uploadFullImage(payload: payload, filename: filename)
            }
        } else {
            statusMessage = "Uploading full image…"
            await uploadFullImage(payload: payload, filename: filename)
        }

        isRecognizing = false
        persistRecognizedCards()
        shouldShowResults = true
    }

    // MARK: - Private recognition helpers

    private func uploadFullImage(payload: RecognitionImagePayload, filename: String) async {
        await recognizeViaSingleImage(data: payload.uploadData, filename: filename, contentType: payload.contentType)
    }

    private func recognizeViaBatch(crops: [UIImage], baseFilename: String) async {
        let stem = (baseFilename as NSString).deletingPathExtension
        var cropPairs: [(data: Data, filename: String)] = []
        for (i, crop) in crops.enumerated() {
            guard let payload = RecognitionImagePayload.generatedJPEG(from: crop) else { continue }
            let ext = payload.preferredFilenameExtension
            cropPairs.append((data: payload.uploadData, filename: "\(stem)-crop-\(i).\(ext)"))
        }

        guard !cropPairs.isEmpty else {
            // All crop encodings failed — fall back.
            statusMessage = "Crop encoding failed, uploading full image…"
            return
        }

        statusMessage = "Uploading \(cropPairs.count) crop(s)…"

        do {
            latestResult = try await apiClient.recognizeBatch(
                crops: cropPairs,
                baseURL: apiBaseURL
            )
            statusMessage = "Recognition finished (\(cropPairs.count) crop(s)). Open Results to inspect."
        } catch {
            statusMessage = "Batch recognition failed: \(error.localizedDescription)"
        }
    }

    private func recognizeViaSingleImage(data: Data, filename: String, contentType: String) async {
        statusMessage = "Uploading full image…"

        do {
            latestResult = try await apiClient.recognizeImage(
                data: data,
                filename: filename,
                contentType: contentType,
                baseURL: apiBaseURL
            )
            statusMessage = "Recognition finished. Open Results to inspect the response."
        } catch {
            statusMessage = "Recognition failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Persistence

    /// Insert recognized cards into SwiftData as inbox items (no collection or deck).
    func persistRecognizedCards() {
        guard let modelContext else { return }
        for card in latestResult.cards {
            let correction = corrections[card.id]
            let item = CollectionItem(from: card, correction: correction)
            item.attachResultEvidence(from: card)
            // A card corrected before saving is confirmed.
            item.isPrintingUncertain = correction == nil && RecognizedCard.isLowConfidence(card.confidence)
            modelContext.insert(item)
        }
    }

}

// MARK: - UserDefaults Clamping

private extension AppModel {
    static func clampAutoScanCaptureDelay(_ value: Double) -> Double {
        guard value > 0 else { return 2.0 }
        return min(max(value, 0.5), 5.0)
    }

    static func clampAutoScanConfidence(_ value: Double) -> Double {
        guard value > 0 else { return 0.5 }
        return min(max(value, 0.3), 0.9)
    }

    static func clampMaxConcurrentUploads(_ value: Int) -> Int {
        guard value > 0 else { return 2 }
        return min(max(value, 1), 6)
    }

    static func clampMotionBurstMotionThreshold(_ value: Double) -> Double {
        guard value > 0 else { return 0.015 }
        return min(max(value, 0.005), 0.050)
    }

    static func clampMotionBurstMinPeakThreshold(_ value: Double) -> Double {
        guard value > 0 else { return 0.05 }
        return min(max(value, 0.020), 0.100)
    }
}

// MARK: - Card Search and Printings

extension AppModel {
    func searchCardNames(query: String) async throws -> [String] {
#if DEBUG
        if let names = await OfflinePrintings.shared.names(matching: query) { return names }
#endif
        return try await apiClient.searchCardNames(query: query, baseURL: apiBaseURL)
    }

    func fetchPrintings(name: String) async throws -> [CardPrinting] {
#if DEBUG
        if let printings = await OfflinePrintings.shared.printings(of: name) { return printings }
#endif
        return try await apiClient.fetchPrintings(name: name, baseURL: apiBaseURL)
    }

    /// The finishes of one printing, which saved cards don't keep. Nil when they can't be found.
    func finishes(name: String, scryfallId: String?) async -> String? {
        guard let scryfallId, let printings = try? await fetchPrintings(name: name) else { return nil }
        return printings.first { $0.scryfallId == scryfallId }?.finishes
    }

    /// False when the printing has no other finish. Lists use only the card data in the app, so a
    /// change never waits for the server.
    func canToggleFoil(_ item: CollectionItem) async -> Bool {
#if DEBUG
        return item.canToggleFoil(among: await OfflinePrintings.shared.printings(of: item.title) ?? [])
#else
        return true
#endif
    }
}

// MARK: - Prices

extension AppModel {
    /// Brings the local price list up to date when it is due. The download is large, so it never
    /// starts while a camera tab is open.
    func updatePrices() async {
        guard let priceStore else { return }
        pricesUpdatedAt = await priceStore.updatedAt
        guard !selectedTab.usesCamera else { return }
        await priceStore.updateIfNeeded()
        pricesUpdatedAt = await priceStore.updatedAt
        priceListInstallCount = await priceStore.installCount
    }

    /// With a local price list, only the exact printing counts, never another one of the same name.
    /// A card that isn't listed gets an empty price, as from the server, so an old one is cleared.
    func fetchPrice(name: String, scryfallId: String?, isFoil: Bool) async throws -> CardPrice {
        if let price = try await localPrice(scryfallId: scryfallId, isFoil: isFoil) { return price }
        do {
            let price = try await apiClient.fetchPrice(
                name: name, scryfallId: scryfallId, isFoil: isFoil, baseURL: apiBaseURL
            )
            // A list that arrived during the request replaces the server's answer, or its failure.
            return try await localPrice(scryfallId: scryfallId, isFoil: isFoil) ?? price
        } catch {
            guard let price = try await localPrice(scryfallId: scryfallId, isFoil: isFoil) else { throw error }
            return price
        }
    }

    /// Nil until a price list is on the phone.
    private func localPrice(scryfallId: String?, isFoil: Bool) async throws -> CardPrice? {
        guard let priceStore, await priceStore.hasPrices else { return nil }
        guard let scryfallId else { return .unlisted }
        return try await priceStore.price(scryfallId: scryfallId, isFoil: isFoil) ?? .unlisted
    }

    /// Changes when a list's saved prices need another look: other cards, or a newer price list.
    func priceRefreshTrigger(for items: [CollectionItem]) -> PriceRefreshTrigger {
        PriceRefreshTrigger(itemIDs: items.map(\.id), priceListInstallCount: priceListInstallCount)
    }

    func refreshPrices(for items: [CollectionItem]) async {
        for item in items {
            guard !Task.isCancelled else { return }
            await refreshPrice(for: item)
        }
    }

    func refreshPrice(for item: CollectionItem) async {
        let request = PriceFetchRequest(item: item)
        do {
            let price = try await fetchPrice(
                name: request.name, scryfallId: request.scryfallId, isFoil: request.isFoil
            )
            guard !Task.isCancelled else { return }
            item.apply(price: price, matching: request)
        } catch {
            guard !Task.isCancelled else { return }
            print("[Prices] Refresh failed for \(request.name): \(error)")
        }
    }
}

// MARK: - Corrections

extension AppModel {
    func saveCorrection(_ correction: CardCorrection) {
        corrections[correction.id] = correction
        persistCorrections()
    }

    func correction(for card: RecognizedCard) -> CardCorrection {
        corrections[card.id] ?? CardCorrection(from: card)
    }

    func resetAPIBaseURL() {
        apiBaseURL = AppConfig.defaultAPIBaseURL
    }

    private func persistCorrections() {
        guard let data = try? JSONEncoder().encode(corrections) else { return }
        preferences.set(data, forKey: correctionsStoreKey)
    }

    private func persistAPIBaseURL() {
        preferences.set(apiBaseURL, forKey: apiBaseURLStoreKey)
    }

    private func persistOnDeviceCrop() {
        preferences.set(onDeviceCropEnabled, forKey: onDeviceCropStoreKey)
    }

    private func loadCorrections() {
        guard
            let data = preferences.data(forKey: correctionsStoreKey),
            let stored = try? JSONDecoder().decode([UUID: CardCorrection].self, from: data)
        else { return }
        corrections = stored
    }
}

// MARK: - Motion Burst Settings

extension AppModel {
    func resetMotionBurstSettings() {
        motionBurstPreset = .balanced
        motionBurstMotionThreshold = 0.015
        motionBurstMinPeakThreshold = 0.05
    }
}

// MARK: - Motion Burst Preset

public enum MotionBurstPreset: String, CaseIterable, Sendable {
    case fast
    case balanced
    case conservative
    case custom

    public var displayName: String {
        switch self {
        case .fast: return "Fast"
        case .balanced: return "Balanced"
        case .conservative: return "Conservative"
        case .custom: return "Custom"
        }
    }

    var configuration: MotionBurstConfiguration {
        switch self {
        case .fast: return .fast
        case .balanced: return .balanced
        case .conservative: return .conservative
        case .custom: return .balanced // Custom uses stored values
        }
    }
}
