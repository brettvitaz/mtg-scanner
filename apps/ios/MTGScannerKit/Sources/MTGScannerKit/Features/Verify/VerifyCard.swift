import SwiftUI

/// What letting go of a dragged card does.
enum VerifySwipe: Equatable {
    case accept
    case reject
    case delete

    /// The action the card is being dragged toward.
    init?(toward drag: CGSize) {
        if drag.width != 0 {
            self = drag.width > 0 ? .accept : .reject
        } else if drag.height < 0 {
            self = .delete
        } else {
            return nil
        }
    }

    /// Keeps a drag on the axis it started on. Dragging down does nothing.
    static func drag(for translation: CGSize, isHorizontal: Bool) -> CGSize {
        isHorizontal ? CGSize(width: translation.width, height: 0)
            : CGSize(width: 0, height: min(0, translation.height))
    }

    /// Deleting takes a longer drag than deciding.
    private var distance: CGFloat { self == .delete ? 160 : 100 }

    /// Reaches 1 when letting go performs the action.
    func progress(of drag: CGSize) -> CGFloat {
        min(1, max(abs(drag.width), abs(drag.height)) / distance)
    }

    var exit: CGSize {
        switch self {
        case .accept: CGSize(width: 900, height: 0)
        case .reject: CGSize(width: -900, height: 0)
        case .delete: CGSize(width: 0, height: -900)
        }
    }

    var symbol: String {
        switch self {
        case .accept: ScanReview.accepted.symbol
        case .reject: ScanReview.rejected.symbol
        case .delete: "trash.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .accept: ScanReview.accepted.color
        case .reject: ScanReview.rejected.color
        case .delete: .gray
        }
    }
}

/// One drag, from touching the page to letting go.
struct VerifyDrag {
    let cardID: UUID?
    let isHorizontal: Bool
    let startedOnPicture: Bool

    init(cardID: UUID?, translation: CGSize, startedOnPicture: Bool) {
        self.cardID = cardID
        isHorizontal = abs(translation.width) > abs(translation.height)
        self.startedOnPicture = startedOnPicture
    }

    /// Where the card belongs. A drag moves only the card it started on, and only the picture can be dragged up.
    func offset(for translation: CGSize, current cardID: UUID?) -> CGSize {
        guard cardID == self.cardID, isHorizontal || startedOnPicture else { return .zero }
        return VerifySwipe.drag(for: translation, isHorizontal: isHorizontal)
    }
}

/// The recognized card, with the scan beside it where there is room.
struct VerifyCard: View {
    let artworkURL: URL?
    let scan: UIImage?
    /// Shows the scan instead of the artwork where only one of them fits.
    let showingScan: Bool
    let drag: CGSize

    private static let spacing: CGFloat = 24

    static func showsBoth(in size: CGSize) -> Bool { size.width >= 600 }

    /// Depends only on the space, so that every card gets the same size.
    static func pictureSize(in size: CGSize) -> CGSize {
        let width = showsBoth(in: size) ? (size.width - spacing) / 2 : size.width
        let height = min(size.height, width * 88 / 63)
        return CGSize(width: max(0, height * 63 / 88), height: max(0, height))
    }

    var body: some View {
        GeometryReader { proxy in
            pictures(both: Self.showsBoth(in: proxy.size), size: Self.pictureSize(in: proxy.size))
                .overlay { stamp }
                .offset(drag)
                .rotationEffect(.degrees(Double(drag.width) / 40))
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func pictures(both: Bool, size: CGSize) -> some View {
        HStack(spacing: Self.spacing) {
            if both || !showingScan || scan == nil {
                artwork.frame(width: size.width, height: size.height).accessibilityLabel("Recognized card")
            }
            if let scan, both || showingScan {
                Image(uiImage: scan).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .frame(width: size.width, height: size.height)
                    .accessibilityLabel("Your scan")
            }
        }
    }

    private var artwork: some View {
        CachedAsyncImage(url: artworkURL) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFit()
            case .empty where artworkURL != nil: ProgressView()
            default: CardImagePlaceholder()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var stamp: some View {
        if let swipe = VerifySwipe(toward: drag) {
            Image(systemName: swipe.symbol)
                .font(.system(size: 96))
                .foregroundStyle(.white, swipe.color)
                .opacity(swipe.progress(of: drag))
                .accessibilityHidden(true)
        }
    }
}
