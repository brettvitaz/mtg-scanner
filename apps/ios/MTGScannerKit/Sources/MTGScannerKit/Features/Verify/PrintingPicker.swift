import SwiftUI

/// Every printing of one card as pictures. A tap picks one and goes back.
struct PrintingPicker: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    let card: CollectionItem
    let onPick: (CardPrinting) -> Void
    private static let columns = [GridItem(.adaptive(minimum: 150), spacing: Spacing.lg, alignment: .top)]

    @State private var viewModel = AddCardViewModel()

    var body: some View {
        content
            .navigationTitle("Printing")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $viewModel.printingFilterText, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Filter by set, code, or number")
            .autocorrectionDisabled(true)
            .toolbar(.hidden, for: .tabBar)
            .task { viewModel.selectName(card.title, using: appModel) }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoadingPrintings {
            ProgressView("Loading printings…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.filteredPrintings.isEmpty {
            ContentUnavailableView {
                Label(viewModel.errorMessage ?? "No printings found.", systemImage: "rectangle.stack")
            } actions: {
                if viewModel.errorMessage != nil {
                    Button("Retry") { viewModel.selectName(card.title, using: appModel) }
                }
            }
        } else {
            ScrollView {
                LazyVGrid(columns: Self.columns, spacing: Spacing.xl) {
                    ForEach(viewModel.filteredPrintings, content: cell)
                }
                .padding(Spacing.lg)
            }
        }
    }

    private func cell(_ printing: CardPrinting) -> some View {
        let isCurrent = printing.scryfallId != nil && printing.scryfallId == card.scryfallId
        return Button {
            onPick(printing)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                picture(of: printing)
                Text(printing.setName ?? printing.setCode).font(.subheadline.weight(.semibold)).lineLimit(2)
                HStack(spacing: Spacing.xs) {
                    Text("\(printing.setCode.uppercased()) #\(printing.collectorNumber ?? "?")")
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                    if isCurrent {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Current printing")
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func picture(of printing: CardPrinting) -> some View {
        CachedAsyncImage(url: printing.scryfallId.flatMap(CardArtwork.pictureURL) ?? printing.artworkURL) { phase in
            if case .success(let image) = phase {
                image.resizable().scaledToFit()
            } else {
                Color.dsBorder
            }
        }
        .aspectRatio(63 / 88, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
