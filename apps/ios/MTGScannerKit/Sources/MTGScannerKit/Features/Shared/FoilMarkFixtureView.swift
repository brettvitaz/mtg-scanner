#if DEBUG
import SwiftUI

/// Every foil mark, and the verify bar for each finish that a printing can settle.
public struct FoilMarkFixtureView: View {
    private static let foil = CollectionItem(title: "Counterspell", edition: "Dominaria Remastered", foil: true)
    private static let nonFoil = CollectionItem(title: "Lightning Bolt", edition: "Double Masters 2022")
    private static let surge = CollectionItem(
        title: "Szarekh, the Silent King", edition: "Warhammer 40,000 Commander", collectorNumber: "1", foil: true,
        scryfallId: "surge-sample"
    )
    private static let etched = CollectionItem(
        title: "Brainstorm", edition: "Strixhaven Mystical Archive", collectorNumber: "13", foil: true,
        scryfallId: "etched-sample"
    )
    private static let treatments = FoilTreatments(lists: [
        FoilTreatment.surge.rawValue: ["surge-sample"], FoilTreatments.etchedChoiceKey: ["etched-sample"]
    ])

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(spacing: Spacing.lg) {
                bar(Self.foil, onlyFinishIsFoil: nil)
                bar(Self.foil, onlyFinishIsFoil: true)
                bar(Self.surge, onlyFinishIsFoil: true)
                bar(Self.etched, onlyFinishIsFoil: nil)
                bar(Self.nonFoil, onlyFinishIsFoil: nil)
                bar(Self.nonFoil, onlyFinishIsFoil: false)
                marks
            }
            .padding(.vertical, Spacing.lg)
        }
        .frame(maxWidth: .infinity)
        .background(Color.dsBackground)
    }

    private func bar(_ card: CollectionItem, onlyFinishIsFoil: Bool?) -> some View {
        VerifyBar(card: card, onlyFinishIsFoil: onlyFinishIsFoil, treatments: Self.treatments, onDecide: { _ in },
                  onToggleFoil: {}, onSelectFinish: { card.setFinish($0) }, onChangeCard: {}, onChoosePrinting: {})
    }

    private var marks: some View {
        Grid(alignment: .leading, horizontalSpacing: Spacing.lg, verticalSpacing: Spacing.sm) {
            row("Foil", treatment: nil)
            ForEach(FoilTreatment.allCases, id: \.self) { row($0.name, treatment: $0) }
        }
        .padding(.horizontal, Spacing.lg)
    }

    private func row(_ name: String, treatment: FoilTreatment?) -> some View {
        GridRow {
            FoilMark(isFoil: true, treatment: treatment, size: 10)
            FoilMark(isFoil: true, treatment: treatment)
            FoilMark(isFoil: true, treatment: treatment, isOnlyFinish: true)
            Text(name).font(.subheadline).foregroundStyle(Color.dsTextPrimary)
        }
    }
}
#endif
