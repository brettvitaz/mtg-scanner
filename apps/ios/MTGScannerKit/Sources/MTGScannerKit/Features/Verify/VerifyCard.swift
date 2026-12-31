import SwiftUI

/// How the card, its scan and its details share the page.
enum VerifyLayout {
    /// One picture at a time, such as on a folded iPhone Duo.
    case single
    /// Both pictures above the details.
    case pair
    /// Both pictures with the details beside them.
    case pairWithSidebar

    init(size: CGSize) {
        self = size.width < 600 ? .single : size.width > size.height ? .pairWithSidebar : .pair
    }
}

/// The recognized card as large as it fits, with the scan beside it where there is room.
struct VerifyCard<Fixes: View>: View {
    let card: CollectionItem
    let scan: UIImage?
    /// Shows the scan instead of the artwork where only one of them fits.
    let showingScan: Bool
    let layout: VerifyLayout
    let dragOffset: CGFloat
    @ViewBuilder let fixes: Fixes

    var body: some View {
        VStack(spacing: Spacing.md) {
            if layout == .pairWithSidebar {
                HStack(spacing: Spacing.xl) {
                    pictures
                    VStack(alignment: .leading, spacing: Spacing.lg) {
                        details
                        fixes
                    }
                    .frame(width: 330)
                }
            } else {
                pictures
                details
                fixes
            }
        }
        .padding(.horizontal, Spacing.lg)
        .padding(.top, Spacing.sm)
    }

    private var pictures: some View {
        HStack(spacing: Spacing.lg) {
            if layout != .single || !showingScan || scan == nil {
                captioned("Recognized card") { artwork }
            }
            if let scan, layout != .single || showingScan {
                captioned("Your scan") {
                    Image(uiImage: scan).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay { stamp }
        .offset(x: dragOffset)
        .rotationEffect(.degrees(Double(dragOffset) / 40))
    }

    private func captioned(_ caption: String, @ViewBuilder picture: () -> some View) -> some View {
        VStack(spacing: Spacing.sm) {
            picture().accessibilityLabel(caption)
            if layout != .single, scan != nil {
                Text(caption).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }

    private var artwork: some View {
        CachedAsyncImage(url: card.artworkURL) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFit()
            case .empty where card.artworkURL != nil: ProgressView()
            default: CardImagePlaceholder()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var stamp: some View {
        if dragOffset != 0 {
            let review: ScanReview = dragOffset > 0 ? .accepted : .rejected
            Image(systemName: review.symbol)
                .font(.system(size: 96))
                .foregroundStyle(.white, review.color)
                .opacity(min(1, abs(dragOffset) / 100))
                .accessibilityHidden(true)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(card.title).font(.title2.bold())
                Spacer(minLength: Spacing.sm)
                if card.quantity > 1 { Text("×\(card.quantity)").font(.title3.monospacedDigit()) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    edition
                    Spacer(minLength: Spacing.sm)
                    printing
                }
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    edition
                    printing
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    prices
                    buyingStatus
                    Spacer(minLength: Spacing.sm)
                    status
                }
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    prices
                    buyingStatus
                    status
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var edition: some View { Text(card.edition).font(.headline) }

    private var printing: some View {
        Text(printingLine).font(.subheadline.monospaced()).foregroundStyle(.secondary)
    }

    private var printingLine: String {
        [card.setCode?.uppercased(), card.collectorNumber.map { "#\($0)" }, card.rarity?.capitalized]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var prices: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
            price("Retail", card.priceRetail)
            price("Buylist", card.priceBuy)
        }
    }

    @ViewBuilder
    private var buyingStatus: some View {
        if card.priceBuy != nil || card.qtyBuying != nil, let label = card.buyingStatusLabel {
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func price(_ label: String, _ value: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(value ?? "—").font(.headline.monospacedDigit())
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var status: some View {
        if let review = card.review {
            Label(review.title, systemImage: review.symbol)
                .font(.subheadline.weight(.semibold)).foregroundStyle(review.color)
        } else if card.isPrintingUncertain {
            Label("Unsure of the printing", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
        }
    }
}
