import Foundation

@MainActor
@Observable
final class AddCardViewModel {
    // MARK: - Name search state

    var searchText: String = ""
    var searchResults: [String] = []
    var isSearching: Bool = false

    // MARK: - Printing selection state

    var selectedName: String?
    var printings: [CardPrinting] = []
    var printingFilterText: String = ""
    var isLoadingPrintings: Bool = false

    // MARK: - Card configuration

    var quantity: Int = 1
    var isFoil: Bool = false
    /// Counts only for a foil copy of a printing that has the choice.
    var isEtched: Bool = false
    @ObservationIgnored var treatments = FoilTreatments.bundled

    /// True once the card was added or picked, which happens only once.
    var isConfirmed: Bool = false

    // MARK: - Error state

    var errorMessage: String?
    var searchError: String?
    private(set) var printingTask: Task<Void, Never>?

    // MARK: - Private

    var searchTask: Task<Void, Never>?
    var lastSearchedQuery: String = ""

    // MARK: - Computed

    var filteredPrintings: [CardPrinting] {
        guard !printingFilterText.isEmpty else { return printings }
        let query = printingFilterText.lowercased()
        return printings.filter { printing in
            printing.setCode.lowercased().contains(query) ||
            (printing.setName ?? "").lowercased().contains(query) ||
            (printing.collectorNumber ?? "").lowercased().contains(query)
        }
    }

    // MARK: - Actions

    func updateSearch(using appModel: AppModel) {
        searchTask?.cancel()
        searchError = nil
        isSearching = false
        let query = searchText
        guard query.count >= 2 else {
            searchResults = []
            isSearching = false
            return
        }
        if query == lastSearchedQuery && !searchResults.isEmpty { return }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, query == searchText else { return }
            await search(query, using: appModel)
        }
    }

    private func search(_ query: String, using appModel: AppModel) async {
        isSearching = true
        do {
            let results = try await appModel.searchCardNames(query: query)
            guard !Task.isCancelled, query == searchText else { return }
            searchResults = results
            lastSearchedQuery = query
        } catch {
            guard !Task.isCancelled, query == searchText else { return }
            searchResults = []
            searchError = error.localizedDescription
        }
        isSearching = false
    }

    func selectName(_ name: String, using appModel: AppModel) {
        printingTask?.cancel()
        selectedName = name
        printings = []
        printingFilterText = ""
        isLoadingPrintings = true
        errorMessage = nil
        printingTask = Task {
            do {
                let results = try await appModel.fetchPrintings(name: name)
                guard !Task.isCancelled, selectedName == name else { return }
                printings = results
            } catch {
                guard !Task.isCancelled, selectedName == name else { return }
                errorMessage = error.localizedDescription
            }
            isLoadingPrintings = false
        }
    }

    func buildCollectionItem(from printing: CardPrinting) -> CollectionItem {
        let item = CollectionItem(from: printing, foil: isFoil, quantity: quantity)
        item.isEtched = finish(of: printing) == .etched
        return item
    }

    func hasEtchedChoice(for printing: CardPrinting) -> Bool {
        isFoil && treatments.hasEtchedChoice(scryfallId: printing.scryfallId)
    }

    func finish(of printing: CardPrinting) -> CardFinish {
        guard isFoil else { return .nonFoil }
        return isEtched && hasEtchedChoice(for: printing) ? .etched : .foil
    }

}
