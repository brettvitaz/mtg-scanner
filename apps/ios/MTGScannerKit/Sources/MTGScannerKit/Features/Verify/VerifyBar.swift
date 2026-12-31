import SwiftUI

/// Reject and Accept, with what was recognized between them. Every card gets the same height.
struct VerifyBar: View {
    let card: CollectionItem
    /// Set when the printing comes in one finish.
    let onlyFinishIsFoil: Bool?
    let onDecide: (ScanReview) -> Void
    let onToggleFoil: () -> Void
    let onChangeCard: () -> Void
    let onChoosePrinting: () -> Void
    @ScaledMetric(relativeTo: .headline) private var height: CGFloat = 80

    var body: some View {
        HStack(spacing: Spacing.sm) {
            decisionButton("Reject", symbol: "xmark", review: .rejected)
            VStack(spacing: 0) {
                name.frame(maxHeight: .infinity)
                printing.frame(maxHeight: .infinity)
                prices.frame(maxHeight: .infinity)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            decisionButton("Accept", symbol: "checkmark", review: .accepted)
        }
        .frame(height: height)
        .frame(maxWidth: 640)
        .padding(.horizontal, Spacing.lg)
        .padding(.vertical, Spacing.sm)
    }

    private func decisionButton(_ title: String, symbol: String, review: ScanReview) -> some View {
        Button { onDecide(review) } label: {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(review.color, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier("verify-\(title.lowercased())")
    }

    private var name: some View {
        HStack(spacing: Spacing.sm) {
            if let review = card.review {
                Image(systemName: review.symbol).foregroundStyle(review.color).accessibilityLabel(review.title)
            }
            changeCardButton
            if card.quantity > 1 { Text("×\(card.quantity)").font(.subheadline.monospacedDigit()) }
            foilButton
        }
    }

    private var changeCardButton: some View {
        Button(action: onChangeCard) {
            HStack(spacing: Spacing.xs) {
                if isNameUnsure { warning }
                Text(card.title).font(.headline).foregroundStyle(isNameUnsure ? Color.orange : Color.dsTextPrimary)
                chevron
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityValue(isNameUnsure ? card.uncertainty ?? "" : "")
        .accessibilityHint("Changes the card")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onChangeCard() }
        .accessibilityIdentifier("verify-name")
    }

    private var foilButton: some View {
        Button(action: onToggleFoil) {
            Image(systemName: "sparkles")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(card.foil ? Color.white : Color.dsAccent)
                .padding(.horizontal, Spacing.sm)
                .frame(maxHeight: .infinity)
                .background(card.foil ? Color.dsAccent : Color.dsSurface, in: Capsule())
                // Reaches further away from the name, which opens another page.
                .contentShape(Rectangle().inset(by: -10).offset(x: 6))
        }
        .buttonStyle(.plain)
        .disabled(isFinishSettled)
        .opacity(isFinishSettled ? 0.5 : 1)
        .accessibilityLabel("Foil")
        .accessibilityHint(isFinishSettled ? "This printing comes in one finish" : "")
        .accessibilityAddTraits(card.foil ? .isSelected : [])
        .accessibilityIdentifier("verify-foil")
    }

    /// A card saved with a finish that doesn't exist can still be corrected.
    private var isFinishSettled: Bool { onlyFinishIsFoil == card.foil }

    private var printing: some View {
        Button(action: onChoosePrinting) {
            HStack(spacing: Spacing.xs) {
                if isPrintingUnsure { warning }
                Text(card.edition)
                if let number = card.collectorNumber { Text("· #\(number)").layoutPriority(1) }
                chevron
            }
            .font(.subheadline)
            .foregroundStyle(isPrintingUnsure ? Color.orange : Color.dsTextSecondary)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Printing, \(card.edition), number \(card.collectorNumber ?? "unknown")")
        .accessibilityValue(isPrintingUnsure ? card.uncertainty ?? "" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onChoosePrinting() }
        .accessibilityIdentifier("verify-printing")
    }

    /// A decision settles the printing.
    private var isUnsure: Bool { card.isPrintingUncertain && card.review == nil }
    private var isNameUnsure: Bool { isUnsure && card.isNameUncertain }
    private var isPrintingUnsure: Bool { isUnsure && !card.isNameUncertain }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.dsAccent)
    }

    /// The number replaces the symbol, because names need the room.
    private var warning: some View {
        Group {
            if let confidence = card.shortConfidence {
                Text(confidence).monospacedDigit()
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
            }
        }
        .font(.caption)
        .foregroundStyle(.orange)
        .fixedSize()
        .accessibilityHidden(true)
    }

    private var prices: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
            price("Retail", card.priceRetail)
            price(card.qtyBuying == 0 ? "Not buying" : "Buylist", card.priceBuy, isOffered: card.qtyBuying != 0)
        }
    }

    private func price(_ label: String, _ value: String?, isOffered: Bool = true) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            Text(label).font(.footnote).foregroundStyle(Color.dsTextSecondary)
            Text(value ?? "—").font(.headline.monospacedDigit())
                .foregroundStyle(isOffered ? Color.dsTextPrimary : Color.dsTextSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
