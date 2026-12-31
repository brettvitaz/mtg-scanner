import SwiftUI

public struct SettingsView: View {
    @Environment(AppModel.self) private var appModel
    @State private var connectionStatus: ConnectionStatus = .idle

    public init() {}

    public var body: some View {
        @Bindable var appModel = appModel
        NavigationStack {
            SettingsForm(
                appModel: appModel,
                connectionStatus: $connectionStatus
            )
            .navigationTitle("Settings")
        }
    }
}

// MARK: - ConnectionStatus

private enum ConnectionStatus {
    case idle
    case testing
    case success
    case failure(String)

    var isTesting: Bool {
        if case .testing = self { return true }
        return false
    }
}

// MARK: - Settings Form

private struct SettingsForm: View {
    @Bindable var appModel: AppModel
    @Binding var connectionStatus: ConnectionStatus

    var body: some View {
        Form {
            apiSection
            if let date = appModel.pricesUpdatedAt {
                Section("Card Kingdom Prices") {
                    PriceAgeLabel(date: date)
                    Text("Saved on this phone. Checked about once a day on Wi-Fi.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            cardKingdomSection
            recognitionSection
            autoScanSection
            motionBurstSection
#if DEBUG
            diagnosticsSection
#endif
        }
    }

    // MARK: - API Section

    @ViewBuilder
    private var apiSection: some View {
        Section("API") {
            TextField("Base URL", text: $appModel.apiBaseURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .textContentType(.URL)
                .onChange(of: appModel.apiBaseURL) { _, _ in connectionStatus = .idle }

            Button("Reset to Default") {
                appModel.resetAPIBaseURL()
                connectionStatus = .idle
            }

            Button("Test Connection") { testConnection() }
                .disabled(connectionStatus.isTesting)

            connectionStatusLabel

            Text(
                "The API address is saved between launches. "
                + "Use your Mac's LAN or tailnet IP instead of "
                + "127.0.0.1 when the app runs on a physical iPhone."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Card Kingdom Section

    @ViewBuilder
    private var cardKingdomSection: some View {
        Section("Send to Card Kingdom") {
            Toggle("Exact Printings", isOn: $appModel.sendsExactPrintings)
                .accessibilityIdentifier("send-exact-printings")
            Text("Adds the set, collector number and foil to each card. "
                 + "When off, only names and quantities are sent.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Recognition Section

    @ViewBuilder
    private var recognitionSection: some View {
        Section("Recognition") {
            Toggle("Show recognition notifications", isOn: $appModel.showRecognitionNotifications)
            Toggle("On-Device Crop", isOn: $appModel.onDeviceCropEnabled)

            Text(
                "When enabled, cards are detected and cropped on-device before upload."
                + " When disabled, the full image is sent to the server."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

#if DEBUG
    // MARK: - Diagnostics Section

    @ViewBuilder
    private var diagnosticsSection: some View {
        Section("Diagnostics") {
            Toggle("On-Device Recognition", isOn: $appModel.debugOfflineStationRecognition)
                .accessibilityIdentifier("debug-offline-station-recognition")
            Text("Station, Table and imported photos aren’t sent to the recognition API. "
                 + "An uncertain printing shows a lower score in Results. "
                 + "If local recognition is unavailable, the image is kept for manual correction. "
                 + "Each scan and its result is also saved in this app’s files for accuracy checks.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Toggle("Main Camera in Table", isOn: $appModel.debugMainCameraInTable)
                .accessibilityIdentifier("debug-main-camera-in-table")
            Text("Table takes photos with the main camera instead of the ultra-wide one. "
                 + "Zoom starts near 2×, and the same zoom shows a page at the same size with either camera. "
                 + "If the picture stays blurry, move the phone farther away. Station doesn’t change.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Toggle("Save Raw Captures to Photos", isOn: $appModel.debugSaveRawCapturesToPhotoLibrary)

            Text("Saves the original camera JPEG before crop or recognition for crop diagnosis.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
#endif

    // MARK: - Auto Scan Section

    @ViewBuilder
    private var autoScanSection: some View {
        Section("Station") {
            captureDelayRow
            confidenceRow
            concurrentUploadsRow
            exposureBiasRow
        }
    }

    // MARK: - Motion Burst Section

    @ViewBuilder
    private var motionBurstSection: some View {
        MotionBurstSectionView(appModel: appModel)
    }

    private var exposureBiasRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Exposure Bias")
                Spacer()
                Text(String(format: "%+.1f EV", appModel.exposureBias))
                    .foregroundStyle(.secondary)
            }
            Slider(value: $appModel.exposureBias, in: -3.0...3.0, step: 0.5)
                .accessibilityLabel("Exposure bias")
                .accessibilityValue(String(format: "%+.1f EV", appModel.exposureBias))
        }
    }

    private var captureDelayRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Capture Delay")
                Spacer()
                Text(String(format: "%.1f s", appModel.autoScanCaptureDelay)).foregroundStyle(.secondary)
            }
            Slider(value: $appModel.autoScanCaptureDelay, in: 0.5...5.0, step: 0.5)
                .accessibilityLabel("Capture delay")
                .accessibilityValue(String(format: "%.1f seconds", appModel.autoScanCaptureDelay))
        }
    }

    private var confidenceRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Detection Confidence")
                Spacer()
                Text(String(format: "%.1f", appModel.autoScanConfidenceThreshold)).foregroundStyle(.secondary)
            }
            Slider(value: $appModel.autoScanConfidenceThreshold, in: 0.3...0.9, step: 0.1)
                .accessibilityLabel("Detection confidence")
                .accessibilityValue(String(format: "%.1f", appModel.autoScanConfidenceThreshold))
        }
    }

    private var concurrentUploadsRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Concurrent Uploads")
                Spacer()
                Text("\(appModel.maxConcurrentUploads)").foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(
                    get: { Double(appModel.maxConcurrentUploads) },
                    set: { appModel.maxConcurrentUploads = Int($0.rounded()) }
                ),
                in: 1...6,
                step: 1
            )
            .accessibilityLabel("Concurrent uploads")
            .accessibilityValue("\(appModel.maxConcurrentUploads)")
        }
    }

    // MARK: - Connection Status

    @ViewBuilder
    private var connectionStatusLabel: some View {
        switch connectionStatus {
        case .idle:
            EmptyView()
        case .testing:
            Text("Testing…").font(.footnote).foregroundStyle(.secondary)
        case .success:
            Text("Connected").font(.footnote).foregroundStyle(.green)
        case .failure(let message):
            Text(message).font(.footnote).foregroundStyle(.red)
        }
    }

    private func testConnection() {
        connectionStatus = .testing
        let baseURL = appModel.apiBaseURL
        Task {
            do {
                try await APIClient().checkHealth(baseURL: baseURL)
                connectionStatus = .success
            } catch {
                connectionStatus = .failure(error.localizedDescription)
            }
        }
    }
}

// MARK: - Motion Burst Section

private struct MotionBurstSectionView: View {
    @Bindable var appModel: AppModel

    var body: some View {
        Section("Motion Detection") {
            presetPicker
            if appModel.motionBurstPreset == .custom {
                motionThresholdRow
                minPeakThresholdRow
            }
            Button("Reset to Defaults") { appModel.resetMotionBurstSettings() }
            Text(
                "Detection sensitivity for card drops. "
                + "Lower motion threshold = more sensitive. "
                + "Higher peak threshold = fewer false triggers from shadows."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private var presetPicker: some View {
        Picker("Preset", selection: $appModel.motionBurstPreset) {
            ForEach(MotionBurstPreset.allCases, id: \.self) { preset in
                Text(preset.displayName).tag(preset)
            }
        }
    }

    private var motionThresholdRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Motion Threshold")
                Spacer()
                Text(String(format: "%.3f", appModel.motionBurstMotionThreshold)).foregroundStyle(.secondary)
            }
            Slider(value: $appModel.motionBurstMotionThreshold, in: 0.005...0.050, step: 0.005)
                .accessibilityLabel("Motion threshold")
        }
    }

    private var minPeakThresholdRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Peak Threshold")
                Spacer()
                Text(String(format: "%.3f", appModel.motionBurstMinPeakThreshold)).foregroundStyle(.secondary)
            }
            Slider(value: $appModel.motionBurstMinPeakThreshold, in: 0.020...0.100, step: 0.005)
                .accessibilityLabel("Peak threshold")
        }
    }
}
