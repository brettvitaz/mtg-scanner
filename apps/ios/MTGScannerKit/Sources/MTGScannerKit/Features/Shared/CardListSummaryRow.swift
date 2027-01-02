import SwiftUI

/// The first row of a card list: how many cards it shows and what they are worth.
struct CardListSummaryRow: View {
    let shown: [CollectionItem]
    let totalQuantity: Int
    /// Keeps its place without the prices, so that the list doesn't move when select mode starts.
    var hidesPrices = false
    @AppStorage("showCardListTotals") private var showTotals = true
    @Environment(AppModel.self) private var appModel: AppModel?

    var body: some View {
        content
            .font(.custom(GeistStyle.caption.family, size: 12, relativeTo: .caption))
            .foregroundStyle(Color.dsTextSecondary)
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .selectionDisabled()
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private var content: some View {
        if showTotals {
            let pricing = CardListPricing(items: shown)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
                    countAndAge
                    Spacer(minLength: 0)
                    totals(pricing, alignment: .trailing)
                        .opacity(hidesPrices ? 0 : 1).accessibilityHidden(hidesPrices)
                }
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    countAndAge
                    totals(pricing, alignment: .leading)
                        .opacity(hidesPrices ? 0 : 1).accessibilityHidden(hidesPrices)
                }
            }
        } else {
            Text(count)
        }
    }

    private var countAndAge: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(count)
            if let date = appModel?.pricesUpdatedAt {
                Text("Prices from \(date.formatted(.dateTime.month(.abbreviated).day()))")
            }
        }
    }

    private func totals(_ pricing: CardListPricing, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.md) { amounts(pricing) }
                VStack(alignment: alignment, spacing: 2) { amounts(pricing) }
            }
            if pricing.retail.isPartial || pricing.buylist.isPartial {
                Text("Some cards have no price").accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func amounts(_ pricing: CardListPricing) -> some View {
        amount("Retail", pricing.retail)
        amount("Buylist", pricing.buylist)
    }

    private func amount(_ label: String, _ total: CardPriceTotal) -> some View {
        Text("\(label) \(Text(total.displayAmount).monospacedDigit().foregroundStyle(Color.dsTextPrimary))")
            .accessibilityLabel(total.accessibilitySummary(label: label))
    }

    private var count: String {
        let quantity = shown.totalQuantity
        return quantity < totalQuantity ? "\(quantity) of \(totalQuantity) cards" : "\(totalQuantity) cards"
    }
}

/// Says how old the Card Kingdom prices are.
struct PriceAgeLabel: View {
    let date: Date

    var body: some View {
        Text("Prices from \(date.formatted(date: .abbreviated, time: .shortened))")
            .font(.custom(GeistStyle.caption.family, size: 11, relativeTo: .caption))
            .foregroundStyle(Color.dsTextSecondary)
    }
}

struct CardListNoMatchesView: View {
    @Bindable var filterState: CardFilterState

    var body: some View {
        ContentUnavailableView {
            Label("No cards match your filters", systemImage: "line.3.horizontal.decrease.circle")
        } actions: {
            Button("Reset filters") { filterState.reset() }
                .buttonStyle(.bordered)
        }
    }
}
