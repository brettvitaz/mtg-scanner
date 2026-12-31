import SwiftUI

/// The mark on a row in a card list.
enum CardMark {
    case accepted, rejected
    /// The scan left the card or its printing open.
    case uncertain

    var symbol: String {
        switch self {
        case .accepted: "checkmark"
        case .rejected: "xmark"
        case .uncertain: "questionmark"
        }
    }

    var color: Color {
        switch self {
        case .accepted: Color(red: 0.42, green: 0.66, blue: 0.48)
        case .rejected: Color(red: 0.80, green: 0.40, blue: 0.38)
        // More red than the gold of rare cards.
        case .uncertain: Color(red: 0.96, green: 0.50, blue: 0.08)
        }
    }
}

extension CollectionItem {
    /// A decision counts more than what the scan was unsure of.
    var mark: CardMark? {
        switch review {
        case .accepted: .accepted
        case .rejected: .rejected
        case nil: isPrintingUncertain ? .uncertain : nil
        }
    }
}

enum CardMarkStyle: String, CaseIterable, Identifiable {
    static let settingKey = "cardMarkStyle"

    case earmark, edgeHighlight

    var id: Self { self }
    var title: String { self == .earmark ? "Earmark" : "Edge Highlight" }
}

private struct CardMarkModifier: ViewModifier {
    @AppStorage(CardMarkStyle.settingKey) private var style = CardMarkStyle.earmark
    let mark: CardMark?

    func body(content: Content) -> some View {
        content
            .background(alignment: .leading) {
                if let mark, style == .edgeHighlight {
                    LinearGradient(
                        colors: [mark.color.opacity(0.22), mark.color.opacity(0)],
                        startPoint: .leading, endPoint: UnitPoint(x: 0.35, y: 0.5)
                    )
                }
            }
            .overlay(alignment: .leading) {
                if let mark, style == .edgeHighlight { mark.color.frame(width: 4).allowsHitTesting(false) }
            }
            .overlay(alignment: .topTrailing) {
                if let mark, style == .earmark { Earmark(mark: mark).allowsHitTesting(false) }
            }
    }
}

private struct Earmark: View {
    let mark: CardMark

    var body: some View {
        FoldedCorner()
            .fill(mark.color)
            .frame(width: 24, height: 24)
            .overlay(alignment: .topTrailing) {
                Image(systemName: mark.symbol)
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(3.5)
            }
    }
}

private struct FoldedCorner: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines([
                CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY)
            ])
            path.closeSubpath()
        }
    }
}

extension View {
    /// Marks a row in the style picked in Settings. Apply it before the row's background.
    func cardMark(_ mark: CardMark?) -> some View { modifier(CardMarkModifier(mark: mark)) }
}
