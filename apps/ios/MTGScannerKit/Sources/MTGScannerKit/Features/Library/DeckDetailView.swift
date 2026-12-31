import SwiftData
import SwiftUI
import UIKit

struct DeckDetailView: View {
    init(deck: Deck, selection: CardListSelectionState = CardListSelectionState()) {
        self.deck = deck
        _selection = State(initialValue: selection)
    }

    @Bindable var deck: Deck
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var selection = CardListSelectionState()
    @State private var showDeleteConfirmation = false
    @State private var exportFile: ExportActivityItem?
    @State private var filterState = CardFilterState()
    @State private var showFilterSheet = false
    @State private var contextDeleteItem: CollectionItem?
    @State private var showAddCard = false
    @State private var showCSVImport = false
    @State private var showListOperation = false
    @State private var selectedCard: RecognizedCard?
    @State private var showSearch = false

    private var isDeleted: Bool { deck.isDeleted || deck.modelContext == nil }

    private var undoIsBlocked: Bool {
        selection.transferRequest != nil || selection.sendRequest != nil || showDeleteConfirmation
        || contextDeleteItem != nil || exportFile != nil || showFilterSheet
        || showAddCard || showCSVImport || showListOperation || selectedCard != nil || isDeleted
    }

    private var displayedItems: [CollectionItem] {
        filterState.apply(to: deck.items)
    }

    var body: some View {
        VStack(spacing: 0) {
            CardListTitleHeader(title: isDeleted ? "Deck Removed" : deck.name)
            Group {
                if isDeleted {
                    ContentUnavailableView(
                        "Deck Removed", systemImage: "rectangle.stack",
                        description: Text("Finish the list action to return to Library.")
                    )
                } else if deck.items.isEmpty {
                    emptyState
                } else {
                    cardListWithToolbar
                }
            }
        }
        .cardDeleteUndo(scope: .deck(deck.id), name: deck.name, blocked: undoIsBlocked)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(selection.isSelecting)
        .toolbarBackground(Color.dsBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationDestination(item: $selectedCard) { card in
            CardDetailView(card: card)
        }
        .toolbar { if !isDeleted { topToolbar } }
        .sheet(item: $selection.transferRequest) { request in
            CardTransferSheet(items: request.items, operation: request.operation) { _ in
                if request.isBulk { exitSelecting() }
            }
        }
        .alert("Delete \(selection.selectedItems.count) card(s)?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) { deleteSelectedItems() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("These cards will be removed from the deck.")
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
            Text("This card will be removed from the deck.")
        }
        .navigationDestination(item: $selection.sendRequest) { request in
            CardKingdomSendView(list: request.list, allowsExactPrinting: appModel.sendsExactPrintings)
        }
        .sheet(item: $exportFile) { item in
            ShareSheet(activityItem: item)
        }
        .sheet(isPresented: $showFilterSheet) {
            FilterSheet(filterState: filterState, items: deck.items)
        }
        .sheet(isPresented: $showListOperation) {
            CardListOperationView(target: .deck(deck))
        }
        .sheet(isPresented: $showCSVImport) {
            CSVImportView(destination: .deck(deck))
        }
        .sheet(isPresented: $showAddCard) {
            AddCardView(confirmTitle: "Add to Deck") { item in
                mergeOrInsert(item, into: deck.items, context: modelContext) {
                    $0.deck = deck
                }
                deck.updatedAt = Date()
            }
        }
        .task(id: appModel.priceRefreshTrigger(for: isDeleted ? [] : deck.items)) {
            if !isDeleted { await appModel.refreshPrices(for: deck.items) }
        }
        .onChange(of: showListOperation) { _, presented in
            if !presented && isDeleted { dismiss() }
        }
    }

    // MARK: - Top Toolbar

    @ToolbarContentBuilder
    private var topToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if selection.isSelecting {
                Button("Select All") { selectAll() }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if selection.isSelecting {
                Menu {
                    ExportMenuContent(items: deck.items, name: deck.name, exportFile: $exportFile)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Export deck")
                Button { exitSelecting() } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel("Exit selection mode")
            } else if !deck.items.isEmpty {
                Button { toggleSearch() } label: {
                    Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                }
                .accessibilityLabel(showSearch ? "Close search" : "Search")
                CardListOverflowMenu(
                    items: deck.items,
                    name: deck.name,
                    exportFile: $exportFile,
                    onSelect: enterSelecting,
                    onAdd: { showAddCard = true },
                    onImport: { showCSVImport = true },
                    onListOperation: { showListOperation = true }
                )
            }
        }
    }

}

// MARK: - Card List + Empty State

private extension DeckDetailView {
    var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 52))
                .foregroundStyle(.secondary)
            Text("No cards in this deck")
                .font(.title3.bold())
            Text("Tap Add Card below, or move cards here from the Results tab or a collection.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Add Card") { showAddCard = true }
                .buttonStyle(.borderedProminent)
            Button("Apply a List") { showListOperation = true }
                .buttonStyle(.bordered)
            Button("Import CSV") { showCSVImport = true }
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var cardListWithToolbar: some View {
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selection.isSelecting { bottomActionBar }
        }
    }

    @ViewBuilder
    var cardListHeader: some View {
        if !selection.isSelecting {
            VStack(spacing: 0) {
                if showSearch {
                    ListSearchField(text: $filterState.searchText)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                SortFilterChipRow(
                    filterState: filterState,
                    showFilterSheet: $showFilterSheet,
                    displayedItems: displayedItems,
                    totalQuantity: deck.items.totalQuantity
                )
            }
            .background(Color.dsBackground)
        }
    }

    @ViewBuilder
    func cardRowView(for item: CollectionItem) -> some View {
        if selection.isSelecting {
            CollectionItemRow(item: item)
        } else {
            CollectionItemRow(
                item: item,
                showQuantityStepper: true,
                onTransfer: { selection.transferRequest = CardTransferRequest(items: [item], operation: $0) },
                onDelete: { contextDeleteItem = item },
                onSwipeDelete: { deleteItem(item) },
                onToggleFoil: { toggleFoil(item) },
                onSwipeToggleFoil: { toggleFoil(item) },
                onNavigate: { selectedCard = item.toRecognizedCard() }
            )
        }
    }

    func toggleSearch() {
        withAnimation(.smooth(duration: 0.2)) {
            showSearch.toggle()
            if !showSearch { filterState.searchText = "" }
        }
    }
}

// MARK: - Bottom Action Bar

extension DeckDetailView {
    var bottomActionBar: some View {
        CardSelectionActionBar(
            isEmpty: selection.selectedItems.isEmpty,
            onTransfer: {
                selection.transferRequest = CardTransferRequest(
                    items: deck.items.filter { selection.selectedItems.contains($0.id) }, operation: $0, isBulk: true
                )
            },
            onSend: { selection.sendSelected(from: deck.items) },
            onDelete: { showDeleteConfirmation = true }
        )
    }
}

// MARK: - Actions

extension DeckDetailView {
    func enterSelecting() {
        showSearch = false
        filterState.searchText = ""
        selection.selectedItems = []
        selection.isSelecting = true
    }

    func exitSelecting() {
        selection.isSelecting = false
        selection.selectedItems = []
    }

    func selectAll() {
        selection.selectedItems = Set(displayedItems.map(\.id))
    }

    func deleteSelectedItems() {
        let items = deck.items.filter { selection.selectedItems.contains($0.id) }
        registerUndo(for: items)
        for item in items {
            modelContext.delete(item)
        }
        deck.updatedAt = Date()
        exitSelecting()
    }

    func deleteItem(_ item: CollectionItem) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        registerUndo(for: [item])
        modelContext.delete(item)
        deck.updatedAt = Date()
    }

    func toggleFoil(_ item: CollectionItem) {
        Task {
            guard await appModel.canToggleFoil(item), item.toggleFoilIfNoDuplicate(in: deck.items) else {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            deck.updatedAt = Date()
            await appModel.refreshPrice(for: item)
        }
    }

    func registerUndo(for items: [CollectionItem]) {
        appModel.deleteUndo.register(items, in: .deck(deck.id))
    }
}
