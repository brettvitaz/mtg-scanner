import SwiftUI

/// Reject and Accept, with what was recognized between them. Every card gets the same height.
struct VerifyBar: View {
    let card: CollectionItem
    /// Set when the printing comes in one finish.
    let onlyFinishIsFoil: Bool?
    var treatments = FoilTreatments.bundled
    let onDecide: (ScanReview) -> Void
    let onToggleFoil: () -> Void
    var onSelectFinish: (CardFinish) -> Void = { _ in }
    let onChangeCard: () -> Void
    let onChoosePrinting: () -> Void
    @State private var showsFinish = false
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
            foilControl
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

    @ViewBuilder
    private var foilControl: some View {
        if treatments.hasEtchedChoice(scryfallId: card.scryfallId) { finishMenu } else { foilButton }
    }

    /// For a printing sold both in foil and etched, where one tap can't tell which one is meant.
    private var finishMenu: some View {
        Menu {
            Picker("Finish", selection: Binding(get: { card.finish }, set: onSelectFinish)) {
                ForEach(finishChoices, id: \.self) { finishLabel($0) }
            }
            .pickerStyle(.inline)
        } label: {
            foilMark
        }
        .menuStyle(.button)
        .buttonStyle(SteadyButtonStyle())
        .accessibilityLabel("Finish")
        .accessibilityValue(card.finish.title)
        .accessibilityIdentifier("verify-finish")
    }

    /// A menu ignores frames, and at its own size the symbol is larger than the system's sparkle.
    private static let etchedMenuIcon: UIImage = {
        let size = CGSize(width: 17, height: 17)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIImage(named: FoilTreatment.etched.symbol, in: .module, with: nil)?
                .draw(in: CGRect(origin: .zero, size: size))
        }.withRenderingMode(.alwaysTemplate)
    }()

    private func finishLabel(_ finish: CardFinish) -> some View {
        Label {
            Text(finish.title)
        } icon: {
            switch finish {
            case .nonFoil: EmptyView()
            case .foil: Image(systemName: "sparkles")
            case .etched: Image(uiImage: Self.etchedMenuIcon)
            }
        }
    }

    private var finishChoices: [CardFinish] {
        onlyFinishIsFoil == true ? [.foil, .etched] : CardFinish.allCases
    }

    private var foilMark: some View {
        FoilMark(isFoil: card.foil, treatment: treatment, isOnlyFinish: isFinishSettled)
            .frame(maxHeight: .infinity)
            // Reaches further away from the name, which opens another page.
            .contentShape(Rectangle().inset(by: -10).offset(x: 6))
    }

    /// Switches the finish, or explains why there is nothing to switch.
    private var foilButton: some View {
        Button { if isFinishSettled { showsFinish = true } else { onToggleFoil() } } label: { foilMark }
            .buttonStyle(SteadyButtonStyle())
            .popover(isPresented: $showsFinish) { finishExplanation.presentationCompactAdaptation(.popover) }
            .accessibilityLabel("Foil")
            .accessibilityValue(treatment?.name ?? "")
            .accessibilityHint(isFinishSettled ? finishReason : "")
            .accessibilityAddTraits(card.foil ? .isSelected : [])
            .accessibilityIdentifier("verify-foil")
    }

    private var finishExplanation: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(card.finishName(in: treatments)).font(.headline)
            Text(finishReason).font(.subheadline).foregroundStyle(Color.dsTextSecondary)
        }
        // The popover would otherwise take over the bar's single line and smaller text.
        .lineLimit(nil)
        .minimumScaleFactor(1)
        .fixedSize(horizontal: false, vertical: true)
        // The popover measures its height at this width. Without it, large text that has to wrap is cut off.
        .frame(idealWidth: 250, maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.lg)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("verify-finish-reason")
    }

    private var treatment: FoilTreatment? { card.foilTreatment(in: treatments) }

    private var finishReason: String { "This printing comes only in \(card.foil ? "foil" : "non-foil")." }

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

/// Dims less than a plain button when pressed, because a dimmed foil mark reads as non-foil.
private struct SteadyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}
