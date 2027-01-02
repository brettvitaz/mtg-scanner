import SwiftUI

/// One button for the order and the filters of a card list.
struct CardListSortFilterMenu: View {
    @Bindable var filterState: CardFilterState
    @Binding var showFilterSheet: Bool

    var body: some View {
        Menu {
            Menu {
                Picker("Sort By", selection: $filterState.sort.field) {
                    ForEach(CardSortField.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text("Sort By")
                Text(filterState.sort.field.displayName)
            }
            Picker("Direction", selection: $filterState.sort.direction) {
                ForEach(SortDirection.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Filter…", systemImage: "slider.horizontal.3") { showFilterSheet = true }
            if filterState.hasFilters {
                Button("Reset Filters", systemImage: "arrow.counterclockwise") { filterState.resetFilters() }
            }
        } label: {
            Label("Sort and Filter", systemImage: symbol)
        }
        .tint(filterState.hasFilters ? Color.dsAccent : nil)
        .accessibilityValue(filterState.hasFilters ? "Filters on" : "Filters off")
    }

    private var symbol: String {
        filterState.hasFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
    }
}
