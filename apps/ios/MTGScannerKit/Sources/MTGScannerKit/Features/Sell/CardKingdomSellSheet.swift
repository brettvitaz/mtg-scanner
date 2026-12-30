import SwiftUI
import UIKit

struct CardKingdomSellRequest: Identifiable {
    let id = UUID()
    let items: [CollectionItem]
}

/// Reviews the selected cards, then opens Card Kingdom's builder with them filled in.
struct CardKingdomSellSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("cardKingdomListFormat") private var format = CardKingdomListFormat.cardName
    @State private var showBuilder = false
    @State private var copied = false
    let list: CardKingdomSellList

    private var link: URL? { CardKingdomBuilderRequest.link(list: list.text(format: format)) }

    var body: some View {
        NavigationStack {
            List {
                summarySection
                formatSection
                previewSection
            }
            .navigationTitle("Sell Cards")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) { continueButton }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) { copyButton }
            }
            .navigationDestination(isPresented: $showBuilder) {
                CardKingdomBuilderScreen(list: list.text(format: format)) { dismiss() }
            }
        }
        .interactiveDismissDisabled(showBuilder)
        .onChange(of: format) { copied = false }
    }

    private var summarySection: some View {
        Section {
            LabeledContent("Cards", value: "\(list.items.totalQuantity)")
            LabeledContent("Listed buylist total", value: list.pricing.buylist.displayAmount)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(list.pricing.buylist.accessibilitySummary(label: "Listed buylist"))
            if list.notBuyingQuantity > 0 {
                LabeledContent("CK not buying", value: "\(list.notBuyingQuantity)")
            }
            if list.unknownBuyingQuantity > 0 {
                LabeledContent("CK status unknown", value: "\(list.unknownBuyingQuantity)")
            }
        } footer: {
            Text(
                "Based on the printings in your list. Card Kingdom sets the final offer, "
                    + "and nothing is sold until you submit it on their site."
            )
        }
    }

    private var formatSection: some View {
        Section {
            Picker("Match by", selection: $format) {
                ForEach(CardKingdomListFormat.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("sell-format")
            Label(format.guidance, systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("sell-guidance")
        } header: {
            Text("Match by")
        }
    }

    private var previewSection: some View {
        Section {
            ForEach(list.lines(format: format), id: \.self) { Text($0).font(.callout) }
        } header: {
            Text("List to send")
        } footer: {
            Text(link == nil
                ? "This list is too long for a link, so Card Kingdom opens inside the app."
                : "Card Kingdom opens in your browser.")
        }
    }

    private var copyButton: some View {
        Button(copied ? "Copied" : "Copy List") {
            UIPasteboard.general.string = list.text(format: format)
            copied = true
        }
    }

    private var continueButton: some View {
        Button(action: openBuilder) {
            Text("Open Card Kingdom").frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .padding()
        .background(.bar)
    }

    private func openBuilder() {
        guard let link else {
            showBuilder = true
            return
        }
        openURL(link) { opened in
            if !opened { showBuilder = true }
        }
    }
}
