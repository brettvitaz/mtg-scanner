import SwiftUI

struct CardListOverflowMenu: View {
    @AppStorage("showCardListTotals") private var showTotals = true

    let items: [CollectionItem]
    let name: String
    @Binding var exportFile: ExportActivityItem?
    var onVerify: (() -> Void)?
    var onClearMarks: (() -> Void)?
    var onAdd: (() -> Void)?
    var onImport: (() -> Void)?
    var onListOperation: (() -> Void)?
    let search: ListSearchButton

    var body: some View {
        Menu { actions } label: { Label("More options", systemImage: "ellipsis") }
    }

    @ViewBuilder
    private var actions: some View {
        if ListSearchButton.isInCardListMenu { search }
        if let onVerify {
            Button(action: onVerify) {
                Label("Verify", systemImage: "checkmark.rectangle.stack")
            }
            .accessibilityIdentifier("results-verify")
        }
        if let onClearMarks {
            Button(action: onClearMarks) {
                Label("Clear Verification Marks", systemImage: "eraser")
            }
            .accessibilityIdentifier("results-clear-marks")
        }
        if let onAdd {
            Button(action: onAdd) {
                Label("Add card manually", systemImage: "plus")
            }
        }
        if let onListOperation {
            Button(action: onListOperation) {
                Label("Apply a List", systemImage: "plus.forwardslash.minus")
            }
        }
        if let onImport {
            Button(action: onImport) {
                Label("Import CSV", systemImage: "square.and.arrow.down")
            }
        }
        Toggle(isOn: $showTotals) {
            Label("Show price totals", systemImage: "dollarsign.circle")
        }
        Divider()
        ExportMenuContent(items: items, name: name, exportFile: $exportFile)
    }
}
