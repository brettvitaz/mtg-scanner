import SwiftData
import SwiftUI

/// Shows scanned cards one at a time, large, to compare with the real ones.
struct VerifyView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var session: VerifySession
    @State private var dragOffset: CGFloat = 0
    @State private var isLeaving = false
    @State private var layout = VerifyLayout.single
    @State private var scan: UIImage?
    @State private var showingScan = false
    @State private var showPrintings = false
    @State private var showCardSearch = false

    private static let swipeDistance: CGFloat = 100

    var body: some View {
        Group {
            if let card = session.current {
                page(for: card)
            } else {
                VerifySummary(session: session).safeAreaInset(edge: .bottom) { undoBar }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.dsBackground)
        .onGeometryChange(for: VerifyLayout.self) { VerifyLayout(size: $0.size) } action: { layout = $0 }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if scan != nil, layout == .single {
                    Button(showingScan ? "Show Artwork" : "Show Scan",
                           systemImage: showingScan ? "photo.on.rectangle.angled" : "camera.viewfinder") {
                        showingScan.toggle()
                    }
                    .accessibilityIdentifier("verify-scan")
                }
                if session.current != nil {
                    Button("Delete Card", systemImage: "trash", action: deleteCard)
                        .accessibilityIdentifier("verify-delete")
                }
                Button("Previous Card", systemImage: "arrow.uturn.backward") { session.goBack() }
                    .disabled(!session.canGoBack)
                    .accessibilityIdentifier("verify-previous")
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { session.errorMessage != nil }, set: { if !$0 { session.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.errorMessage ?? "")
        }
        .onChange(of: session.current?.id, initial: true) {
            scan = session.current?.resultScanImage
            showingScan = false
        }
        .task(id: session.current?.id) { await loadUpcomingPictures() }
    }

    private var title: String {
        session.current == nil ? "Verify" : "\(session.position + 1) of \(session.cards.count)"
    }

    private func page(for card: CollectionItem) -> some View {
        VerifyCard(card: card, scan: scan, showingScan: showingScan, layout: layout,
                   dragOffset: dragOffset) { fixes(for: card) }
            .id(card.id)
            .contentShape(Rectangle())
            .gesture(swipe)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    undoBar
                    decisionButtons
                }
            }
            .navigationDestination(isPresented: $showPrintings) {
                PrintingPicker(card: card) { apply($0, foil: card.foil, to: card) }
            }
            .sheet(isPresented: $showCardSearch) {
                AddCardView(confirmTitle: "Use Card", initialFoil: card.foil,
                            onPick: { apply($0, foil: $1, to: card) }, onAdd: { _ in })
            }
    }

    // MARK: - Deciding

    private var decisionButtons: some View {
        HStack(spacing: Spacing.md) {
            decisionButton("Reject", symbol: "xmark", review: .rejected)
            decisionButton("Accept", symbol: "checkmark", review: .accepted)
        }
        .padding(.horizontal, Spacing.lg)
        .padding(.vertical, Spacing.sm)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }

    private func decisionButton(_ title: String, symbol: String, review: ScanReview) -> some View {
        Button { decide(review) } label: {
            Label(title, systemImage: symbol).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(review.color)
        .accessibilityIdentifier("verify-\(title.lowercased())")
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard !isLeaving, abs(value.translation.width) > abs(value.translation.height) else { return }
                dragOffset = value.translation.width
            }
            .onEnded { value in
                guard !isLeaving else { return }
                if abs(dragOffset) >= Self.swipeDistance {
                    decide(value.translation.width > 0 ? .accepted : .rejected)
                } else {
                    withAnimation(.snappy) { dragOffset = 0 }
                }
            }
    }

    private func decide(_ review: ScanReview) {
        guard !isLeaving else { return }
        isLeaving = true
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.12)) {
            dragOffset = review == .accepted ? 900 : -900
        } completion: {
            let saved = session.decide(review, in: modelContext)
            UINotificationFeedbackGenerator().notificationOccurred(saved && review == .accepted ? .success : .warning)
            dragOffset = 0
            isLeaving = false
        }
    }

    // MARK: - Deleting

    @ViewBuilder
    private var undoBar: some View {
        if let deletion = session.deletion {
            HStack {
                Text("Deleted \(deletion.title)").lineLimit(1)
                Spacer(minLength: Spacing.sm)
                Button("Undo") { session.undoDelete(in: modelContext, undo: appModel.deleteUndo) }
                    .fontWeight(.semibold)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("verify-undo-delete")
            }
            .font(.subheadline)
            .padding(.horizontal, Spacing.lg)
            .frame(maxWidth: 640)
        }
    }

    private func deleteCard() {
        guard !isLeaving else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        session.deleteCurrent(in: modelContext, undo: appModel.deleteUndo)
    }

    // MARK: - Fixing

    private func fixes(for card: CollectionItem) -> some View {
        HStack(spacing: Spacing.sm) {
            Toggle(isOn: Binding(get: { card.foil }, set: { _ in toggleFoil(card) })) {
                Label("Foil", systemImage: "sparkles").frame(minHeight: 32)
            }
            .toggleStyle(.button)
            .accessibilityIdentifier("verify-foil")
            Button { showPrintings = true } label: { Text("Printing").frame(minHeight: 32) }
                .accessibilityIdentifier("verify-printing")
            Button { showCardSearch = true } label: { Text("Change Card").frame(minHeight: 32) }
        }
        .buttonStyle(.bordered)
        .lineLimit(1)
    }

    private func toggleFoil(_ card: CollectionItem) {
        do {
            try ResultCorrectionSave.toggleFoil(items: [card], context: modelContext, baseURL: appModel.apiBaseURL)
            updateAfterFix(card)
        } catch {
            session.errorMessage = "The finish could not be saved. Please try again."
        }
    }

    private func apply(_ printing: CardPrinting, foil: Bool, to card: CollectionItem) {
        let draft = CardEditDraft(card: card.toRecognizedCard())
        draft.select(printing, foil: foil)
        guard draft.save(item: card, context: modelContext, merge: false,
                         feedbackBaseURL: appModel.apiBaseURL) else {
            session.errorMessage = draft.errorMessage
            return
        }
        // The detail page shows the printing kept here.
        var correction = CardCorrection(from: card.toRecognizedCard())
        correction.selectedPrintingSnapshot = printing
        appModel.saveCorrection(correction)
        updateAfterFix(card)
    }

    private func updateAfterFix(_ card: CollectionItem) {
        Task { await appModel.retryRecognitionFeedback() }
        Task { await appModel.refreshPrice(for: card) }
    }

    private func loadUpcomingPictures() async {
        for url in session.upcoming.compactMap(\.artworkURL) {
            await CardPictureCache.load(url)
        }
    }
}

/// Follows the pass with what is left to do.
private struct VerifySummary: View {
    @Environment(\.dismiss) private var dismiss
    let session: VerifySession

    var body: some View {
        let rejected = session.count(.rejected)
        let undecided = session.count(nil)
        ContentUnavailableView {
            Label(undecided == 0 ? "All Verified" : "End of List", systemImage: "checkmark.rectangle.stack")
        } description: {
            Text("\(session.count(.accepted)) accepted, \(rejected) rejected, \(undecided) not verified")
        } actions: {
            if undecided > 0 {
                Button("Verify Remaining") { session.restart(with: nil) }.buttonStyle(.borderedProminent)
            }
            if rejected > 0 {
                Button("Go Through Rejected") { session.restart(with: .rejected) }.buttonStyle(.bordered)
                    .accessibilityIdentifier("verify-rejected-pass")
            }
            Button("Back to Results") { dismiss() }
        }
    }
}
