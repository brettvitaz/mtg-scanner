import Foundation
import SwiftData
import SwiftUI

@MainActor
@Observable
public final class AppModel {
    var corrections: [UUID: CardCorrection] = [:]

    /// SwiftData model context, set after app launch.
    public var modelContext: ModelContext?
    var showRecognitionNotifications: Bool {
        didSet { preferences.set(showRecognitionNotifications, forKey: "show_recognition_notifications") }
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
    /// Off by default: the list is about 50 MB, at most once a day.
    var downloadsPricesOnlyOnWiFi: Bool {
        didSet { preferences.set(downloadsPricesOnlyOnWiFi, forKey: pricesOnlyOnWiFiKey) }
    }
#if DEBUG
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
    private(set) var selectedTab = AppTab.table
    private(set) var newlyScannedCardCount = 0
    /// Navigation path for the Results tab — reset to dismiss detail views.
    var resultsNavigationPath = NavigationPath()
    let deleteUndo = CardDeleteUndoStore()

    /// Torch level to restore when returning to scan view (same session only, not persisted)
    var lastTorchLevel: Float = 0

    private let cardData: OfflinePrintings
    private let correctionsStoreKey = "card_corrections"
    private let sendsExactPrintingsKey = "card_kingdom_send_exact_printings"
    private let pricesOnlyOnWiFiKey = "card_kingdom_prices_only_on_wifi"
#if DEBUG
    private let debugSaveRawCapturesKey = "debug_save_raw_captures_to_photo_library"
#endif
    private let autoScanCaptureDelayKey = "auto_scan_capture_delay"
    private let autoScanConfidenceKey = "auto_scan_confidence_threshold"
    private let motionBurstPresetKey = "motion_burst_preset"
    private let motionBurstMotionThresholdKey = "motion_burst_motion_threshold"
    private let motionBurstMinPeakThresholdKey = "motion_burst_min_peak_threshold"
    private let exposureBiasKey = "exposure_bias"

    private let preferences: UserDefaults

    private let priceStore: CardKingdomPriceStore?
    /// When Card Kingdom made the price list in use. Nil until there is one.
    private(set) var pricesUpdatedAt: Date?
    /// Changes when a new price list arrives, so open screens know to refresh.
    private(set) var priceListInstallCount = 0

    /// Tests and previews leave `downloadsPrices` off, so they never reach Card Kingdom's site.
    public convenience init(preferences: UserDefaults = .standard, downloadsPrices: Bool = false) {
        self.init(
            preferences: preferences, priceStore: downloadsPrices ? CardKingdomPriceStore() : nil
        )
    }

    init(
        preferences: UserDefaults = .standard, priceStore: CardKingdomPriceStore?, cardData: OfflinePrintings = .shared
    ) {
        self.cardData = cardData
        self.priceStore = priceStore
        self.preferences = preferences
        self.showRecognitionNotifications =
            preferences.object(forKey: "show_recognition_notifications") as? Bool ?? true
        self.sendsExactPrintings = preferences.bool(forKey: sendsExactPrintingsKey)
        self.downloadsPricesOnlyOnWiFi = preferences.bool(forKey: pricesOnlyOnWiFiKey)
#if DEBUG
        self.debugSaveRawCapturesToPhotoLibrary =
            preferences.object(forKey: debugSaveRawCapturesKey) as? Bool ?? false
#endif
        let storedDelay = preferences.double(forKey: autoScanCaptureDelayKey)
        self.autoScanCaptureDelay = Self.clampAutoScanCaptureDelay(storedDelay)
        let storedConf = preferences.double(forKey: autoScanConfidenceKey)
        self.autoScanConfidenceThreshold = Self.clampAutoScanConfidence(storedConf)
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
    /// Throws only when the card data is missing from the app.
    func searchCardNames(query: String) async throws -> [String] {
        try await cardData.names(matching: query)
    }

    /// Empty for an unknown card. Throws only when the card data is missing from the app.
    func fetchPrintings(name: String) async throws -> [CardPrinting] {
        try await cardData.printings(of: name)
    }

    /// The finishes of one printing, which saved cards don't keep. Nil when they can't be found.
    func finishes(name: String, scryfallId: String?) async -> String? {
        guard let scryfallId, let printings = try? await fetchPrintings(name: name) else { return nil }
        return printings.first { $0.scryfallId == scryfallId }?.finishes
    }

    /// False when the printing has no other finish.
    func canToggleFoil(_ item: CollectionItem) async -> Bool {
        item.canToggleFoil(among: (try? await fetchPrintings(name: item.title)) ?? [])
    }
}

// MARK: - Prices

extension AppModel {
    /// Brings the local price list up to date when it is due, also while the camera is on. Measured on a
    /// phone, a download left the live outline at full speed and slowed recognition only for about a second.
    func updatePrices() async {
        guard let priceStore else { return }
        pricesUpdatedAt = await priceStore.updatedAt
        await priceStore.updateIfNeeded(onlyOnWiFi: downloadsPricesOnlyOnWiFi)
        pricesUpdatedAt = await priceStore.updatedAt
        priceListInstallCount = await priceStore.installCount
    }

    /// Nil until a price list is on the phone. Only the exact printing counts, never another one of the same name.
    /// A card that isn't listed gets an empty price, so an old one is cleared.
    func fetchPrice(scryfallId: String?, finish: CardFinish) async throws -> CardPrice? {
        guard let priceStore, await priceStore.hasPrices else { return nil }
        guard let scryfallId else { return .unlisted }
        return try await priceStore.price(scryfallId: scryfallId, finish: finish) ?? .unlisted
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
            guard let price = try await fetchPrice(scryfallId: request.scryfallId, finish: request.finish),
                  !Task.isCancelled else { return }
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

    private func persistCorrections() {
        guard let data = try? JSONEncoder().encode(corrections) else { return }
        preferences.set(data, forKey: correctionsStoreKey)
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
