import SwiftUI

struct CSVOperationReviewScreen: View {
    @Bindable var viewModel: CardListOperationViewModel
    let onDone: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        List {
            if viewModel.receipt == nil {
                Section {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(viewModel.target.name).font(CSVImportStyle.heading)
                        Text(viewModel.plan?.toolName ?? "CSV")
                            .font(CSVImportStyle.metadata).foregroundStyle(CSVImportStyle.secondaryText)
                    }
                }
                .listRowBackground(Color.dsBackground)
                .listRowSeparator(.hidden)
            }
            CardListOperationReview(viewModel: viewModel)
                .listRowBackground(Color.dsBackground)
            if dynamicTypeSize.isAccessibilitySize && !viewModel.wasUndone {
                Section { footer }.listRowInsets(EdgeInsets())
            }
        }
        .modifier(CSVImportListStyle())
        .navigationTitle("Review Changes")
        .navigationBarTitleDisplayMode(.inline)
        // Until Undo, going back would offer the rows that were just applied again.
        .navigationBarBackButtonHidden(viewModel.receipt != nil && !viewModel.wasUndone)
        .toolbar {
            if viewModel.receipt != nil {
                SheetCheckmark(title: "Done", identifier: "list-operation-done", action: onDone)
            }
        }
        .bottomBar {
            if !dynamicTypeSize.isAccessibilitySize && !viewModel.wasUndone {
                footer.frame(maxWidth: CSVImportStyle.contentWidth)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var footer: some View {
        CardListOperationFooter(viewModel: viewModel)
    }
}
