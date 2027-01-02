import SwiftUI

/// Foil is a filled mark and non-foil an outline, so they differ in more than color.
/// A gold ring means that the printing comes only in foil. Without an outline it comes only in non-foil.
struct FoilMark: View {
    let isFoil: Bool
    let treatment: FoilTreatment?
    let isOnlyFinish: Bool
    @ScaledMetric private var size: CGFloat

    init(isFoil: Bool, treatment: FoilTreatment? = nil, isOnlyFinish: Bool = false, size: CGFloat = 13) {
        self.isFoil = isFoil
        self.treatment = treatment
        self.isOnlyFinish = isOnlyFinish
        _size = ScaledMetric(wrappedValue: size, relativeTo: .footnote)
    }

    var body: some View {
        HStack(spacing: size * 0.25) {
            Image(systemName: "sparkles").font(.system(size: size, weight: .semibold))
            if isFoil, let treatment {
                Image(treatment.symbol, bundle: .module).resizable().frame(width: size, height: size)
            }
        }
        .foregroundStyle(isFoil ? Color.dsOnFoil : Color.dsTextSecondary)
        .padding(.horizontal, size * 0.55)
        .padding(.vertical, size * 0.2)
        .background(isFoil ? Color.dsFoil : Color.clear, in: Capsule())
        .overlay {
            if !isFoil && !isOnlyFinish { Capsule().strokeBorder(Color.dsTextSecondary, lineWidth: 1) }
        }
        .padding(hasRing ? size * 0.25 : 0)
        .overlay { if hasRing { Capsule().strokeBorder(Color.dsFoilOnly, lineWidth: size * 0.14) } }
        .fixedSize()
    }

    private var hasRing: Bool { isFoil && isOnlyFinish }
}
