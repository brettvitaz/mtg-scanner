import SwiftUI

/// Three-stage modal flow for manually adding a card to a collection or deck, or picking another card.
///
/// Stage 1 — Name Search: typeahead by card name
/// Stage 2 — Printing Selection: filterable list of printings for the chosen name
/// Stage 3 — Confirm & Add: image preview, quantity stepper, foil toggle, check mark
struct AddCardView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    let confirmTitle: String
    let onAdd: (CollectionItem) -> Void
    private var isPicking: Bool { onPick != nil }
    let initialName: String?
    let initialFinish: CardFinish
    let onPick: ((CardPrinting, CardFinish) -> Void)?

    /// Adds a new card.
    init(confirmTitle: String = "Add to Collection", viewModel: AddCardViewModel = AddCardViewModel(),
         onAdd: @escaping (CollectionItem) -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.confirmTitle = confirmTitle
        self.onAdd = onAdd
        initialName = nil
        initialFinish = .nonFoil
        onPick = nil
    }

    /// Picks another card or printing for an existing one.
    init(initialName: String? = nil, initialFinish: CardFinish, viewModel: AddCardViewModel = AddCardViewModel(),
         onPick: @escaping (CardPrinting, CardFinish) -> Void) {
        _viewModel = State(initialValue: viewModel)
        confirmTitle = "Change Card"
        onAdd = { _ in }
        self.initialName = initialName
        self.initialFinish = initialFinish
        self.onPick = onPick
    }

    @State private var viewModel: AddCardViewModel
    @State private var navigationPath: [AddCardRoute] = []

    var body: some View {
        NavigationStack(path: $navigationPath) {
            nameSearchView
                .navigationDestination(for: AddCardRoute.self) { route in
                    switch route {
                    case .printings:
                        printingSelectionView
                    case .confirm(let printing):
                        confirmView(printing: printing)
                    }
                }
        }
        .task {
            viewModel.isFoil = initialFinish != .nonFoil
            viewModel.isEtched = initialFinish == .etched
            guard let initialName else { return }
            viewModel.selectName(initialName, using: appModel)
            navigationPath = [.printings]
        }
    }

    // MARK: - Stage 1: Name Search

    private var nameSearchView: some View {
        VStack(spacing: 0) {
            // A system search field collapses to a button on a folded iPhone Duo.
            ListSearchField(text: $viewModel.searchText, prompt: "Card name")
            nameResults
        }
        .navigationTitle(isPicking ? "Change Card" : "Add Card")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SheetCloseButton { dismiss() }
            }
        }
        .onChange(of: viewModel.searchText) { _, _ in
            viewModel.updateSearch(using: appModel)
        }
    }

    private var nameResults: some View {
        Group {
            if viewModel.isSearching {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.searchError {
                ContentUnavailableView {
                    Label(error, systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Retry") { viewModel.updateSearch(using: appModel) }
                }
            } else if viewModel.searchResults.isEmpty && viewModel.searchText.count >= 2 {
                Text("No cards found.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.searchResults.isEmpty {
                Text("Start typing a card name.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.searchResults, id: \.self) { name in
                    Button(name) {
                        viewModel.selectName(name, using: appModel)
                        navigationPath.append(.printings)
                    }
                    .foregroundStyle(.primary)
                }
                .listStyle(.plain)
            }
        }
    }

    // MARK: - Stage 2: Printing Selection

    private var printingSelectionView: some View {
        VStack(spacing: 0) {
            ListSearchField(text: $viewModel.printingFilterText, prompt: "Filter by set, code, or number",
                            focusesOnAppear: false)
            printingResults
        }
        .navigationTitle(viewModel.selectedName ?? "Select Edition")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var printingResults: some View {
        Group {
            if viewModel.isLoadingPrintings {
                ProgressView("Loading editions…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.filteredPrintings.isEmpty {
                let message = viewModel.errorMessage
                    ?? (viewModel.printings.isEmpty ? "No printings found." : "No printings match the filter.")
                ContentUnavailableView {
                    Label(message, systemImage: "rectangle.stack")
                } actions: {
                    if viewModel.errorMessage != nil, let name = viewModel.selectedName {
                        Button("Retry") { viewModel.selectName(name, using: appModel) }
                    }
                }
            } else {
                List(viewModel.filteredPrintings) { printing in
                    Button {
                        navigationPath.append(.confirm(printing))
                    } label: {
                        PrintingRow(printing: printing)
                    }
                    .foregroundStyle(.primary)
                }
                .listStyle(.plain)
            }
        }
    }

    // MARK: - Stage 3: Confirm & Add

    @ViewBuilder
    func confirmView(printing: CardPrinting) -> some View {
        @Bindable var vm = viewModel
        List {
            Section { CardPrintingImage(printing: printing) }
            cardIdentitySection(printing: printing)
            Section("Options") {
                if !isPicking {
                    Stepper("Quantity: \(viewModel.quantity)", value: $vm.quantity, in: 1...99)
                }
                foilToggle(for: printing, isFoil: $vm.isFoil)
                if viewModel.hasEtchedChoice(for: printing) {
                    Toggle(CardFinish.etched.title, isOn: $vm.isEtched).accessibilityIdentifier("card-add-etched")
                }
            }
        }
        .navigationTitle(confirmTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { confirmationToolbar(printing: printing) }
        .onAppear { normalizeFinish(for: printing) }
    }

    @ToolbarContentBuilder
    private func confirmationToolbar(printing: CardPrinting) -> some ToolbarContent {
        SheetCheckmark(title: isPicking ? "Use Card" : "Add", identifier: "add-card-confirm") {
            // On iOS 27 the page still takes taps while it closes.
            guard !viewModel.isConfirmed else { return }
            viewModel.isConfirmed = true
            if let onPick {
                onPick(printing, viewModel.finish(of: printing))
            } else {
                onAdd(viewModel.buildCollectionItem(from: printing))
            }
            dismiss()
        }
    }

    private func normalizeFinish(for printing: CardPrinting) {
        if printing.isFoilOnly {
            viewModel.isFoil = true
        } else if printing.isNonFoilOnly {
            viewModel.isFoil = false
        }
    }

    @ViewBuilder
    private func foilToggle(for printing: CardPrinting, isFoil: Binding<Bool>) -> some View {
        if printing.isFoilOnly {
            Toggle("Foil", isOn: .constant(true)).disabled(true)
        } else if printing.isNonFoilOnly {
            Toggle("Foil", isOn: .constant(false)).disabled(true)
        } else {
            Toggle("Foil", isOn: isFoil)
        }
    }

    @ViewBuilder
    private func cardIdentitySection(printing: CardPrinting) -> some View {
        Section("Card") {
            LabeledContent("Name", value: printing.name)
            LabeledContent("Set", value: printing.setName ?? printing.setCode)
            if let cn = printing.collectorNumber {
                LabeledContent("Number", value: "#\(cn)")
            }
            if let rarity = printing.rarity {
                LabeledContent("Rarity") { RarityBadge(rarity: rarity) }
            }
        }
    }

}

// MARK: - Navigation Route

private enum AddCardRoute: Hashable {
    case printings
    case confirm(CardPrinting)
}
