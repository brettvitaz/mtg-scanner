import SwiftData
import SwiftUI

/// Shows scanned cards one at a time, large, to compare with the real ones.
struct VerifyView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var session: VerifySession
    @State private var drag = CGSize.zero
    @State private var currentDrag: VerifyDrag?
    @GestureState private var isDragging = false
    @State private var isOpening = true
    @State private var isLeaving = false
    @State private var showsBothPictures = false
    @State private var scan: UIImage?
    @State private var onlyFinishIsFoil: Bool?
    @State private var hasSideToolbar = false
    @State private var pictureFrame = CGRect.zero
    @State private var showingScan = false
    @State private var showPrintings = false
    @State private var showCardSearch = false
    @State private var detailCard: RecognizedCard?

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
        // Accept and Reject appear where the lowest row was, so a second tap on that row would decide its card.
        .allowsHitTesting(!isOpening)
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            isOpening = false
        }
        // High priority, so that a swipe that starts on a button decides the card too.
        .highPriorityGesture(swipe, including: session.current == nil ? .subviews : .all)
        .onChange(of: isDragging) { if !isDragging { dragStopped() } }
        // Here rather than on the page, which goes away when its card is moved out of Results.
        .navigationDestination(item: $detailCard) { CardDetailView(card: $0, resultScope: true) }
        .onChange(of: detailCard) { if detailCard == nil { session.skipMissingCards() } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .blocksBackSwipe()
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
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pictureFrame = $0 }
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
            AddCardView(confirmTitle: "Use Card", initialFinish: card.isFoilAssumed ? .nonFoil : card.finish,
                        onPick: { apply($0, finish: $1, to: card) }, onAdd: { _ in })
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
            if let card = session.current {
                if canSwitchPicture {
                    Button(showingScan ? "Show Artwork" : "Show Scan",
                           systemImage: "rectangle.2.swap") { showingScan.toggle() }
                        .accessibilityIdentifier("verify-show-scan")
                }
                Button("Show Details", systemImage: "info.circle") { showDetails(of: card) }
                    .accessibilityIdentifier("verify-details")
                if hasSideToolbar {
                    otherActions
                } else if #unavailable(iOS 27) {
                    Menu("More Options", systemImage: "ellipsis") { otherActions }
                        .accessibilityIdentifier("verify-more")
                }
            }
        }
        // The system's own menu, which also takes buttons that don't fit in the bar.
        if #available(iOS 27, *), session.current != nil, !hasSideToolbar {
            ToolbarOverflowMenu { otherActions }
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

    private func showDetails(of card: CollectionItem) {
        guard !isLeaving else { return }
        detailCard = card.toRecognizedCard()
    }

    private func undo() {
        guard !isLeaving else { return }
        session.undoLastStep(in: modelContext, undo: appModel.deleteUndo)
    }

    // MARK: - Finishing a card

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                // Noted even while a card leaves, so that this drag does not decide the next one.
                let started = started(value)
                currentDrag = started
                guard !isLeaving else { return }
                drag = started.offset(for: value.translation, current: session.current?.id)
            }
            .onEnded { value in
                let offset = started(value).offset(for: value.translation, current: session.current?.id)
                currentDrag = nil
                guard !isLeaving else { return }
                if let swipe = VerifySwipe(toward: offset), swipe.progress(of: offset) == 1 {
                    finish(swipe)
                } else {
                    withAnimation(.snappy) { drag = .zero }
                }
            }
    }

    private func started(_ value: DragGesture.Value) -> VerifyDrag {
        currentDrag ?? VerifyDrag(cardID: session.current?.id, translation: value.translation,
                                  startedOnPicture: pictureFrame.contains(value.startLocation))
    }

    /// Puts the card back when iOS cancels a drag, for example for a call. `onEnded` is not called then.
    private func dragStopped() {
        currentDrag = nil
        guard !isLeaving else { return }
        withAnimation(.snappy) { drag = .zero }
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
            try ResultCorrectionSave.setFinish(finish, of: card, context: modelContext)
            updateAfterFix(card)
        } catch {
            session.errorMessage = "The finish could not be saved. Please try again."
        }
    }

    private func apply(_ printing: CardPrinting, finish: CardFinish? = nil, to card: CollectionItem) {
        let draft = CardEditDraft(card: card.toRecognizedCard())
        if let finish { draft.select(printing, finish: finish) } else { draft.correct(to: printing) }
        guard draft.save(item: card, context: modelContext, merge: false) else {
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
