import SwiftUI

/// The recognized card as large as it fits, with the scan beside it where there is room.
struct VerifyCard<Fixes: View>: View {
    let card: CollectionItem
    let isWide: Bool
    let dragOffset: CGFloat
    @ViewBuilder let fixes: Fixes
    @State private var scan: UIImage?
    @State private var showingScan = false

    var body: some View {
        VStack(spacing: Spacing.md) {
            if isWide {
                HStack(spacing: Spacing.xl) {
                    pictures
                    VStack(alignment: .leading, spacing: Spacing.lg) {
                        details
                        fixes
                    }
                    .frame(width: 300)
                }
            } else {
                if scan != nil { sourcePicker }
                pictures
                details
                fixes
            }
        }
        .padding(.horizontal, Spacing.lg)
        .padding(.top, Spacing.sm)
        .onAppear { scan = card.resultScanImage }
    }

    private var sourcePicker: some View {
        Picker("Image source", selection: $showingScan) {
            Text("Artwork").tag(false)
            Text("Scan").tag(true)
        }
        .pickerStyle(.segmented)
    }

    private var pictures: some View {
        HStack(spacing: Spacing.lg) {
            if isWide || !showingScan || scan == nil {
                artwork.accessibilityLabel("Recognized card")
            }
            if let scan, isWide || showingScan {
                Image(uiImage: scan).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Your scan")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay { stamp }
        .offset(x: dragOffset)
        .rotationEffect(.degrees(Double(dragOffset) / 40))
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            Text(card.edition).font(.headline)
            Text(printingLine).font(.subheadline.monospaced()).foregroundStyle(.secondary)
            status
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var printingLine: String {
        [card.setCode?.uppercased(), card.collectorNumber.map { "#\($0)" }, card.rarity?.capitalized]
            .compactMap { $0 }.joined(separator: " · ")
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
