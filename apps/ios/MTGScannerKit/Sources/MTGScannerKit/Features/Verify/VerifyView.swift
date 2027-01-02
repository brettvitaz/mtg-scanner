import SwiftData
import SwiftUI

/// Shows scanned cards one at a time, large, to compare with the real ones.
struct VerifyView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var session: VerifySession
    @State private var drag = CGSize.zero
    @State private var isHorizontalDrag: Bool?
    @State private var isLeaving = false
    @State private var showsBothPictures = false
    @State private var scan: UIImage?
    @State private var onlyFinishIsFoil: Bool?
    @State private var hasSideToolbar = false
    @State private var showingScan = false
    @State private var showPrintings = false
    @State private var showCardSearch = false

    var body: some View {
        Group {
            if let card = session.current {
                page(for: card)
            } else {
                VerifySummary(session: session)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.dsBackground)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbar }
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
        .task(id: session.current?.scryfallId) { await loadFinish() }
        .readsSideToolbar($hasSideToolbar)
        .task(id: session.current?.id) { await loadUpcomingPictures() }
    }

    private var title: String {
        session.current == nil ? "Verify" : "\(session.position + 1) of \(session.cards.count)"
    }

    private func page(for card: CollectionItem) -> some View {
        VStack(spacing: 0) {
            VerifyCard(artworkURL: card.artworkURL, scan: scan, showingScan: showingScan, drag: drag)
                .contentShape(Rectangle())
                .onTapGesture { if canSwitchPicture { showingScan.toggle() } }
                .gesture(swipe)
                .padding(.horizontal, Spacing.lg)
                .onGeometryChange(for: Bool.self) { VerifyCard.showsBoth(in: $0.size) } action: {
                    showsBothPictures = $0
                }
            VerifyBar(card: card, onlyFinishIsFoil: onlyFinishIsFoil,
                      onDecide: { finish($0 == .accepted ? .accept : .reject) },
                      onToggleFoil: { toggleFoil(card) }, onSelectFinish: { setFinish($0, of: card) },
                      onChangeCard: { showCardSearch = true }, onChoosePrinting: { showPrintings = true })
        }
        .id(card.id)
        .navigationDestination(isPresented: $showPrintings) {
            PrintingPicker(card: card) { apply($0, to: card) }
        }
        .sheet(isPresented: $showCardSearch) {
            AddCardView(confirmTitle: "Use Card", initialFoil: card.foil && !card.isFoilAssumed,
                        onPick: { apply($0, foil: $1, to: card) }, onAdd: { _ in })
        }
    }

    private var canSwitchPicture: Bool { scan != nil && !showsBothPictures }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Takes the place of the count, so that nothing on the page moves.
        if let deletion = session.deletion {
            ToolbarItem(placement: .principal) {
                Button(action: undo) {
                    HStack(spacing: Spacing.sm) {
                        Image(systemName: "trash").foregroundStyle(.secondary)
                        Text(deletion.title).lineLimit(1).foregroundStyle(.primary)
                        Text("Undo").fontWeight(.semibold).foregroundStyle(Color.dsAccent).fixedSize()
                    }
                    .font(.subheadline)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Undo deleting \(deletion.title)")
                .accessibilityIdentifier("verify-undo-delete")
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Undo Last Step", systemImage: "arrow.uturn.backward", action: undo)
                .disabled(!session.canUndo)
                .accessibilityIdentifier("verify-undo")
            if session.current != nil {
                if canSwitchPicture {
                    Button(showingScan ? "Show Artwork" : "Show Scan",
                           systemImage: showingScan ? "photo" : "camera.viewfinder") { showingScan.toggle() }
                        .accessibilityIdentifier("verify-show-scan")
                }
                if hasSideToolbar {
                    otherActions
                } else {
                    Menu("More Options", systemImage: "ellipsis") { otherActions }
                        .accessibilityIdentifier("verify-more")
                }
            }
        }
    }

    /// A toolbar along the side, as on a folded iPhone Duo, has room for these.
    @ViewBuilder
    private var otherActions: some View {
        Button("Change Card", systemImage: "pencil") { showCardSearch = true }
            .accessibilityIdentifier("verify-change-card")
        Button("Delete Card", systemImage: "trash", role: .destructive) { finish(.delete) }
            .accessibilityIdentifier("verify-delete")
    }

    private func undo() {
        guard !isLeaving else { return }
        session.undoLastStep(in: modelContext, undo: appModel.deleteUndo)
    }

    // MARK: - Finishing a card

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard !isLeaving else { return }
                let isHorizontal = isHorizontalDrag ?? (abs(value.translation.width) > abs(value.translation.height))
                isHorizontalDrag = isHorizontal
                drag = VerifySwipe.drag(for: value.translation, isHorizontal: isHorizontal)
            }
            .onEnded { _ in
                isHorizontalDrag = nil
                guard !isLeaving else { return }
                if let swipe = VerifySwipe(toward: drag), swipe.progress(of: drag) == 1 {
                    finish(swipe)
                } else {
                    withAnimation(.snappy) { drag = .zero }
                }
            }
    }

    private func finish(_ swipe: VerifySwipe) {
        guard !isLeaving else { return }
        isLeaving = true
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.12)) {
            drag = swipe.exit
        } completion: {
            perform(swipe)
            drag = .zero
            isLeaving = false
        }
    }

    private func perform(_ swipe: VerifySwipe) {
        switch swipe {
        case .accept, .reject:
            let saved = session.decide(swipe == .accept ? .accepted : .rejected, in: modelContext)
            UINotificationFeedbackGenerator().notificationOccurred(saved && swipe == .accept ? .success : .warning)
        case .delete:
            session.deleteCurrent(in: modelContext, undo: appModel.deleteUndo)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    // MARK: - Fixing

    private func toggleFoil(_ card: CollectionItem) {
        setFinish(card.foil ? .nonFoil : .foil, of: card)
    }

    private func setFinish(_ finish: CardFinish, of card: CollectionItem) {
        do {
            try ResultCorrectionSave.setFinish(finish, of: card, context: modelContext, baseURL: appModel.apiBaseURL)
            updateAfterFix(card)
        } catch {
            session.errorMessage = "The finish could not be saved. Please try again."
        }
    }

    private func apply(_ printing: CardPrinting, foil: Bool? = nil, to card: CollectionItem) {
        let draft = CardEditDraft(card: card.toRecognizedCard())
        if let foil { draft.select(printing, foil: foil) } else { draft.correct(to: printing) }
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

    private func loadFinish() async {
        onlyFinishIsFoil = nil
        guard let card = session.current else { return }
        let finishes = await appModel.finishes(name: card.title, scryfallId: card.scryfallId)
        guard !Task.isCancelled else { return }
        onlyFinishIsFoil = CardPrinting.onlyFinishIsFoil(finishes)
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

private extension View {
    /// Tells whether the system puts the toolbar along a side of the screen.
    @ViewBuilder
    func readsSideToolbar(_ hasSideToolbar: Binding<Bool>) -> some View {
        if #available(iOS 27.1, *) {
            modifier(SideToolbarReader(hasSideToolbar: hasSideToolbar))
        } else {
            self
        }
    }
}

@available(iOS 27.1, *)
private struct SideToolbarReader: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var edge
    @Binding var hasSideToolbar: Bool

    func body(content: Content) -> some View {
        content.onChange(of: edge, initial: true) { hasSideToolbar = edge != nil }
    }
}
