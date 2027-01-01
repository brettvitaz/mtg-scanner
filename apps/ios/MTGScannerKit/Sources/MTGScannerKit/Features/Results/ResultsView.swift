import SwiftData
import SwiftUI
import UIKit

public struct ResultsView: View {
    private let makeSelectionBar: (CardSelectionActionBar) -> AnyView

    public init() {
        makeSelectionBar = { AnyView($0) }
    }

    init(selection: Set<UUID>, makeSelectionBar: @escaping (CardSelectionActionBar) -> AnyView = { AnyView($0) }) {
        self.makeSelectionBar = makeSelectionBar
        let state = CardListSelectionState()
        state.isSelecting = !selection.isEmpty
        state.selectedItems = selection
        _selection = State(initialValue: state)
    }

    init(selection: CardListSelectionState) {
        makeSelectionBar = { AnyView($0) }
        _selection = State(initialValue: selection)
    }

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Query(
        filter: #Predicate<CollectionItem> { $0.collection == nil && $0.deck == nil },
        sort: \CollectionItem.addedAt,
        order: .reverse
    )
    private var inboxItems: [CollectionItem]

    @State private var selection = CardListSelectionState()
    @State private var showDeleteConfirmation = false
    @State private var exportFile: ExportActivityItem?
    @State private var filterState = CardFilterState()
    @State private var showFilterSheet = false
    @State private var contextDeleteItem: CollectionItem?
    @State private var showSearch = false
    @State private var showFinishSaveError = false
    @State private var showClearMarks = false
    @State private var verifySession: VerifySession?

    private var undoIsBlocked: Bool {
        selection.isSelecting || selection.transferRequest != nil || selection.sendRequest != nil
        || showDeleteConfirmation || contextDeleteItem != nil || showClearMarks || exportFile != nil || showFilterSheet
        || !appModel.resultsNavigationPath.isEmpty || verifySession != nil
    }

    private var displayedItems: [CollectionItem] {
        filterState.apply(to: inboxItems)
    }

    private var selectedItems: [CollectionItem] {
        selection.selected(in: displayedItems)
    }

    public var body: some View {
        @Bindable var appModel = appModel
        NavigationStack(path: $appModel.resultsNavigationPath) {
            VStack(spacing: 0) {
                if !selection.isSelecting { CardListTitleHeader(title: "Results") }
                Group {
                    if inboxItems.isEmpty {
                        emptyState
                    } else {
                        cardListWithToolbar
                    }
                }
            }
            .cardDeleteUndo(scope: .results, name: "Results", blocked: undoIsBlocked)
            .cardSelectionBars(selection, shown: displayedItems)
            .toolbarBackground(Color.dsBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { topToolbar }
            .navigationDestination(for: RecognizedCard.self) { card in
                CardDetailView(card: card, resultScope: true)
                    .environment(appModel)
            }
            .navigationDestination(item: $selection.sendRequest) { request in
                CardKingdomSendView(list: request.list, allowsExactPrinting: appModel.sendsExactPrintings)
            }
            .navigationDestination(item: $verifySession) { VerifyView(session: $0) }
        }
        .sheet(item: $selection.transferRequest) { request in
            CardTransferSheet(items: request.items, operation: request.operation) { _ in
                if request.isBulk { selection.finish() }
            }
        }
        .alert("Delete \(selectedItems.count) card(s)?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) { deleteSelectedItems() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("These cards will be removed from Results.")
        }
        .alert("Delete \"\(contextDeleteItem?.title ?? "")\"?", isPresented: Binding(
            get: { contextDeleteItem != nil },
            set: { if !$0 { contextDeleteItem = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let item = contextDeleteItem {
                    deleteItem(item)
                    contextDeleteItem = nil
                }
            }
            Button("Cancel", role: .cancel) { contextDeleteItem = nil }
        } message: {
            Text("This card will be removed from Results.")
        }
        .alert("Could not save finish", isPresented: $showFinishSaveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your changes could not be saved. Please try again.")
        }
        .clearVerificationMarks(on: inboxItems, isPresented: $showClearMarks)
        .sheet(item: $exportFile) { item in
            ShareSheet(activityItem: item)
        }
        .sheet(isPresented: $showFilterSheet) {
            FilterSheet(filterState: filterState, items: inboxItems)
        }
        .task(id: appModel.priceRefreshTrigger(for: inboxItems)) {
            await appModel.refreshPrices(for: inboxItems)
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.and.text.magnifyingglass")
                .font(.system(size: 52))
                .foregroundStyle(Color.dsTextSecondary)
            Text("No results yet")
                .font(.geist(.sectionHeading))
                .foregroundStyle(Color.dsTextPrimary)
            Text("Scan a card to see recognition results here.")
                .font(.geist(.body))
                .foregroundStyle(Color.dsTextSecondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.dsBackground)
    }

    // MARK: - Card List

    private var cardListWithToolbar: some View {
        List(selection: $selection.selectedItems) {
            Section {
                ForEach(displayedItems) { cardRowView(for: $0) }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .overlay {
            if displayedItems.isEmpty {
                CardListNoMatchesView(filterState: filterState)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.dsBackground)
        .environment(\.editMode, selection.isSelecting ? .constant(.active) : .constant(.inactive))
        .safeAreaInset(edge: .top, spacing: 0) { cardListHeader }
    }

    private var cardListHeader: some View {
        VStack(spacing: 0) {
            if showSearch {
                ListSearchField(text: $filterState.searchText)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if !selection.isSelecting {
                SortFilterChipRow(
                    filterState: filterState,
                    showFilterSheet: $showFilterSheet,
                    displayedItems: displayedItems,
                    totalQuantity: inboxItems.totalQuantity
                )
            }
        }
        .background(Color.dsBackground)
    }

    @ViewBuilder
    private func cardRowView(for item: CollectionItem) -> some View {
        if selection.isSelecting {
            CollectionItemRow(item: item)
        } else {
            CollectionItemRow(
                item: item,
                onTransfer: { selection.transferRequest = CardTransferRequest(items: [item], operation: $0) },
                onDelete: { contextDeleteItem = item },
                onSwipeDelete: { deleteItem(item) },
                onToggleFoil: { toggleFoil(item) },
                onSwipeToggleFoil: { toggleFoil(item) },
                onNavigate: { appModel.resultsNavigationPath.append(item.toRecognizedCard()) },
                onVerify: { verify(from: item) }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { toggleFoil(item) })
        }
    }

    // MARK: - Top Toolbar

    @ToolbarContentBuilder
    private var topToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if !selection.isSelecting, !inboxItems.isEmpty {
                Button {
                    withAnimation(.smooth(duration: 0.2)) {
                        showSearch.toggle()
                        if !showSearch { filterState.searchText = "" }
                    }
                } label: {
                    Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                }
                .accessibilityLabel(showSearch ? "Close search" : "Search")
                CardListOverflowMenu(
                    items: inboxItems,
                    name: "results",
                    exportFile: $exportFile,
                    onVerify: displayedItems.isEmpty ? nil : { verify(from: nil) },
                    onClearMarks: inboxItems.contains { $0.review != nil } ? { showClearMarks = true } : nil
                )
            }
        }
        CardSelectionToolbar(
            selection: selection, shown: { displayedItems }, canSelect: !inboxItems.isEmpty,
            actions: { makeSelectionBar(bottomActionBar) }
        )
    }

}

// MARK: - Bottom Action Bar

extension ResultsView {
    var bottomActionBar: CardSelectionActionBar {
        CardSelectionActionBar(
            selection: selection, shown: displayedItems, exportName: "results", exportFile: $exportFile,
            onToggleFoil: toggleSelectedFoil,
            onDelete: { showDeleteConfirmation = true }
        )
    }
}

// MARK: - Actions

private extension ResultsView {
    /// Goes through the cards in the order shown, from the given card or the first one not yet verified.
    func verify(from item: CollectionItem?) {
        verifySession = VerifySession(list: displayedItems, startingAt: item?.id)
    }

    func deleteSelectedItems() {
        let items = selectedItems
        registerUndo(for: items)
        for item in items {
            modelContext.delete(item)
        }
        selection.finish()
    }

    func deleteItem(_ item: CollectionItem) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        registerUndo(for: [item])
        modelContext.delete(item)
    }

    func toggleFoil(_ item: CollectionItem) {
        Task {
            guard await appModel.canToggleFoil(item) else {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            }
            guard saveFinishChanges([item]) else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            await appModel.refreshPrice(for: item)
        }
    }

    func toggleSelectedFoil() {
        let selected = selectedItems
        Task {
            var items: [CollectionItem] = []
            for item in selected where await appModel.canToggleFoil(item) { items.append(item) }
            guard !items.isEmpty, saveFinishChanges(items) else {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            let fetchRequests = items.map { PriceFetchRequest(item: $0) }
            let results = await fetchPrices(for: fetchRequests)
            for (id, price) in results {
                guard
                    let price,
                    let item = items.first(where: { $0.id == id }),
                    let request = fetchRequests.first(where: { $0.id == id })
                else { continue }
                item.apply(price: price, matching: request)
            }
        }
    }

    private func saveFinishChanges(_ items: [CollectionItem]) -> Bool {
        do {
            try ResultCorrectionSave.toggleFoil(items: items, context: modelContext, baseURL: appModel.apiBaseURL)
            Task { await appModel.retryRecognitionFeedback() }
            return true
        } catch {
            print("[Results] Could not save finish correction: \(error)")
            showFinishSaveError = true
            return false
        }
    }

    func fetchPrices(for requests: [PriceFetchRequest]) async -> [(UUID, CardPrice?)] {
        await withTaskGroup(of: (UUID, CardPrice?).self) { group in
            for req in requests {
                group.addTask {
                    let price = try? await self.appModel.fetchPrice(
                        name: req.name, scryfallId: req.scryfallId, isFoil: req.isFoil
                    )
                    return (req.id, price)
                }
            }
            var collected: [(UUID, CardPrice?)] = []
            for await result in group {
                collected.append(result)
            }
            return collected
        }
    }

    func registerUndo(for items: [CollectionItem]) {
        appModel.deleteUndo.register(items, in: .results)
    }
}

// MARK: - Hashable conformance for NavigationLink

extension RecognizedCard: Hashable {
    static func == (lhs: RecognizedCard, rhs: RecognizedCard) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
