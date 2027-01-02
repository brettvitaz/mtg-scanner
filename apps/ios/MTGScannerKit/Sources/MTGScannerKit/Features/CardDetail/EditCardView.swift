import SwiftUI

struct EditCardView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @State var draft: CardEditDraft
    var scan: UIImage?
    var initialScanSelected = false
    let onSave: (CardEditDraft, Bool) -> Bool
    let requiresMerge: (CardEditDraft) -> Bool
    @State private var showingScan = false
    @State private var showImageViewer = false
    @State private var didSelectInitialImage = false
    @State private var picker: CardEditPicker?
    @State private var showMergeConfirmation = false
    @State private var showDiscardQuestion = false

    var body: some View {
        @Bindable var draft = draft
        NavigationStack {
            List {
                Section {
                    ResultCardImage(imageURL: draft.printing.artworkURL, scan: scan,
                                    showingScan: $showingScan) { showImageViewer = true }
                }
                Section("Card") {
                    Text(draft.printing.name).font(.headline)
                    PrintingRow(printing: draft.printing)
                    Button("Change Card") { picker = .name }
                    Button("Change Printing") { picker = .printing }
                }
                Section("Options") {
                    Toggle("Foil", isOn: $draft.isFoil)
                        .accessibilityIdentifier("card-edit-foil")
                        .disabled(draft.printing.isFoilOnly || draft.printing.isNonFoilOnly)
                    if draft.hasEtchedChoice {
                        Toggle(CardFinish.etched.title, isOn: $draft.isEtched)
                            .accessibilityIdentifier("card-edit-etched")
                    }
                }
                if let error = draft.errorMessage {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Edit Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { editorToolbar }
        }
        .asksBeforeSwipingAway(draft.hasChanges, isAsking: $showDiscardQuestion)
        .task { await draft.loadFinishes(appModel.finishes) }
        .onAppear {
            guard !didSelectInitialImage else { return }
            didSelectInitialImage = true
            showingScan = initialScanSelected
        }
        .fullScreenCover(isPresented: $showImageViewer) {
            FullscreenImageView(imageUrl: showingScan ? nil : draft.printing.artworkURL,
                                uiImage: showingScan ? scan : nil)
        }
        .sheet(item: $picker) { selection in
            AddCardView(
                confirmTitle: "Use Card",
                initialName: selection == .printing ? draft.printing.name : nil,
                initialFinish: draft.finishToKeep,
                onPick: { draft.select($0, finish: $1) }, onAdd: { _ in }
            )
        }
        .alert("Merge with existing card?", isPresented: $showMergeConfirmation) {
            Button("Merge") { save(merge: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This printing and finish already exist here. Merge will combine their quantities.")
        }
    }

    @ToolbarContentBuilder
    private var editorToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            SheetCloseButton {
                if draft.hasChanges { showDiscardQuestion = true } else { dismiss() }
            }
            .discardChangesQuestion(isPresented: $showDiscardQuestion) { dismiss() }
        }
        if #available(iOS 27, *) {
            // Keeps Save in sight when the bar runs out of room.
            ToolbarItem(placement: .topBarPinnedTrailing) { saveButton.buttonStyle(.glassProminent) }
        } else if #available(iOS 26, *) {
            ToolbarItem(placement: .confirmationAction) { saveButton.buttonStyle(.glassProminent) }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                saveButton.buttonStyle(.borderedProminent).buttonBorderShape(.circle)
            }
        }
    }

    private var saveButton: some View {
        Button("Save", systemImage: "checkmark") {
            if requiresMerge(draft) {
                showMergeConfirmation = true
            } else {
                save(merge: false)
            }
        }
        .accessibilityIdentifier("card-edit-save")
    }

    private func save(merge: Bool) {
        if onSave(draft, merge) { dismiss() }
    }
}

private enum CardEditPicker: String, Identifiable {
    case name, printing
    var id: String { rawValue }
}
