import SwiftUI

struct CardTransferRequest: Identifiable {
    let id = UUID()
    let items: [CollectionItem]
    let operation: CardTransferOperation
    var isBulk = false
}

/// The select mode actions, one system toolbar item each. Every action needs a title and a symbol: the
/// iPhone Duo leaves items without both out of its side bar.
struct CardSelectionActionBar: View {
    let selection: CardListSelectionState
    let shown: [CollectionItem]
    let exportName: String
    @Binding var exportFile: ExportActivityItem?
    var onToggleFoil: (() -> Void)?
    let onDelete: () -> Void

    private var selected: [CollectionItem] { selection.selected(in: shown) }

    var body: some View {
        Group {
            Button("Copy…", systemImage: "doc.on.doc") { selection.transferSelected(from: shown, operation: .copy) }
            gap
            Button("Move…", systemImage: "folder") { selection.transferSelected(from: shown, operation: .move) }
            gap
            Button("Send…", systemImage: "paperplane") { selection.sendSelected(from: shown) }
                .accessibilityLabel("Send to Card Kingdom")
            gap
            if let onToggleFoil {
                Button("Toggle Foil", systemImage: "sparkles", action: onToggleFoil)
                gap
            }
            Menu("Export", systemImage: "square.and.arrow.up") {
                ExportMenuContent(items: selected, name: exportName, exportFile: $exportFile)
            }
            gap
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
        .disabled(selected.isEmpty)
    }

    /// Before iOS 26 the system packs the items at the leading edge.
    @ViewBuilder
    private var gap: some View {
        if #unavailable(iOS 26) { Spacer() }
    }
}
