import SwiftUI
import UIKit

/// Navigation value for the send page.
struct CardKingdomSendRequest: Identifiable, Hashable {
    let id = UUID()
    let list: CardKingdomCardList

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Reviews the selected cards, then opens Card Kingdom's builder with them filled in.
struct CardKingdomSendView: View {
    @Environment(\.openURL) private var openURL
    @AppStorage("cardKingdomListFormat") private var format = CardKingdomListFormat.exactPrinting
    @State private var showBuilder = false
    @State private var copied = false
    let list: CardKingdomCardList

    private var link: URL? { CardKingdomBuilderRequest.link(lines: list.lines(format: format)) }

    var body: some View {
        List {
            summarySection
            formatSection
            previewSection
        }
        .navigationTitle("Send to Card Kingdom")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { continueButton }
        .navigationDestination(isPresented: $showBuilder) {
            CardKingdomBuilderScreen(lines: list.lines(format: format))
        }
        .onChange(of: format) { copied = false }
    }

    private var summarySection: some View {
        Section {
            LabeledContent("Cards", value: "\(list.totalQuantity)")
            totalRow("Buylist", total: list.buylist)
            totalRow("Retail", total: list.retail)
            if list.notBuyingQuantity > 0 {
                LabeledContent("CK not buying", value: "\(list.notBuyingQuantity)")
            }
            if list.unknownBuyingQuantity > 0 {
                LabeledContent("CK status unknown", value: "\(list.unknownBuyingQuantity)")
            }
        } footer: {
            Text(
                "Prices are for the printings in your list. Buylist leaves out cards CK isn’t buying. "
                    + "Use the list to sell, buy or build a deck. "
                    + "Nothing is bought or sold until you submit it on Card Kingdom’s site."
            )
        }
    }

    private func totalRow(_ label: String, total: CardPriceTotal) -> some View {
        LabeledContent("\(label) total", value: total.displayAmount)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(total.accessibilitySummary(label: label))
    }

    private var formatSection: some View {
        Section {
            Picker("Match by", selection: $format) {
                ForEach(CardKingdomListFormat.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("send-format")
            Label(format.guidance, systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("send-guidance")
            if format == .exactPrinting, list.unknownPrintingQuantity > 0 {
                LabeledContent("Sent by name only", value: "\(list.unknownPrintingQuantity)")
            }
        } header: {
            Text("Match by")
        }
    }

    private var previewSection: some View {
        Section {
            copyButton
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
