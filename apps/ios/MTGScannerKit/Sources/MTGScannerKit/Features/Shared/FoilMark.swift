import SwiftUI

/// Foil is a filled mark and non-foil an outline, so they differ in more than color.
struct FoilMark: View {
    let isFoil: Bool
    /// The printing comes in this finish only.
    var isLocked = false
    @ScaledMetric private var size: CGFloat

    init(isFoil: Bool, isLocked: Bool = false, size: CGFloat = 13) {
        self.isFoil = isFoil
        self.isLocked = isLocked
        _size = ScaledMetric(wrappedValue: size, relativeTo: .footnote)
    }

    var body: some View {
        HStack(spacing: size * 0.2) {
            Image(systemName: "sparkles").font(.system(size: size, weight: .semibold))
            if isLocked { Image(systemName: "lock.fill").font(.system(size: size * 0.65)) }
        }
        .foregroundStyle(isFoil ? Color.dsOnFoil : Color.dsTextSecondary)
        .padding(.horizontal, size * 0.55)
        .padding(.vertical, size * 0.2)
        .background(isFoil ? Color.dsFoil : Color.clear, in: Capsule())
        .overlay { if !isFoil { Capsule().strokeBorder(Color.dsTextSecondary, lineWidth: 1) } }
        .fixedSize()
    }
}
