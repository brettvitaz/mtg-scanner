import SwiftUI
import UIKit

/// Navigation value for the send page.
struct CardKingdomSendRequest: Identifiable, Hashable {
    let id = UUID()
    let list: CardKingdomCardList

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

private struct HorizontalEdges: Equatable {
    static let space = "card-kingdom-send"
    var left: CGFloat = 0
    var right: CGFloat = 0

    init() {}

    init(_ proxy: GeometryProxy) {
        let frame = proxy.frame(in: .named(Self.space))
        left = frame.minX
        right = frame.maxX
    }
}

/// Opens the builder in the default browser, or inside the app when a link can't carry the list.
@MainActor
@Observable
final class CardKingdomBuilderOpener {
    var showsInAppPage = false

    func open(_ link: URL?, with openURL: OpenURLAction) {
        guard let link else {
            showsInAppPage = true
            return
        }
        openURL(link) { opened in
            if !opened { self.showsInAppPage = true }
        }
    }
}

/// Reviews the selected cards, then opens Card Kingdom's builder with them filled in.
struct CardKingdomSendView: View {
    @Environment(\.openURL) private var openURL
    @AppStorage(CardKingdomListFormat.preferenceKey) private var chosenFormat = CardKingdomListFormat.exactPrinting
    @State private var opener: CardKingdomBuilderOpener
    @State private var copied = false
    @State private var cardEdges: HorizontalEdges?
    @State private var barEdges = HorizontalEdges()
    let list: CardKingdomCardList
    let allowsExactPrinting: Bool

    init(
        list: CardKingdomCardList, allowsExactPrinting: Bool,
        opener: CardKingdomBuilderOpener = CardKingdomBuilderOpener()
    ) {
        self.list = list
        self.allowsExactPrinting = allowsExactPrinting
        _opener = State(initialValue: opener)
    }

    private var format: CardKingdomListFormat { allowsExactPrinting ? chosenFormat : .cardName }

    private var link: URL? { CardKingdomBuilderRequest.link(lines: list.lines(format: format)) }

    var body: some View {
        List {
            Group {
                summarySection
                formatSection
                previewSection
            }
            .listRowBackground(rowBackground)
        }
        .navigationTitle("Send to Card Kingdom")
        .navigationBarTitleDisplayMode(.inline)
        .bottomBar { continueButton }
        .coordinateSpace(.named(HorizontalEdges.space))
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(isPresented: $opener.showsInAppPage) {
            CardKingdomBuilderScreen(lines: list.lines(format: format))
        }
        .onChange(of: format) { copied = false }
    }

    /// The standard row color, measured so the button can line up with the cards.
    private var rowBackground: some View {
        Color(.secondarySystemGroupedBackground)
            .onGeometryChange(for: HorizontalEdges.self, of: HorizontalEdges.init) { cardEdges = $0 }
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
        LabeledContent {
            Text(total.displayAmount)
        } label: {
            Text("\(label) total")
            if total.isPartial { Text("Partial") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(total.accessibilitySummary(label: label))
    }

    private var formatSection: some View {
        Section {
            if allowsExactPrinting {
                Picker("Match by", selection: $chosenFormat) {
                    ForEach(CardKingdomListFormat.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("send-format")
            }
            Label(format.guidance, systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("send-guidance")
            if format == .exactPrinting, list.unknownPrintingQuantity > 0 {
                LabeledContent("Sent by name only", value: "\(list.unknownPrintingQuantity)")
            }
        } header: {
            if allowsExactPrinting { Text("Match by") }
        } footer: {
            if !allowsExactPrinting { Text("To send the set and foil too, turn on Exact Printings in Settings.") }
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
        Button { opener.open(link, with: openURL) } label: {
            Text("Open Card Kingdom").frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        // List margins vary by device, and differ between the two sides on iPhone Duo.
        .padding(.leading, cardEdges.map { $0.left - barEdges.left } ?? 16)
        .padding(.trailing, cardEdges.map { barEdges.right - $0.right } ?? 16)
        .padding(.vertical)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: HorizontalEdges.self, of: HorizontalEdges.init) { barEdges = $0 }
    }
}
