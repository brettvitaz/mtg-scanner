import SwiftUI

/// Select and its Done checkmark, Select All, and the bar of actions, for every list of cards.
struct CardSelectionToolbar<Actions: View>: ToolbarContent {
    let selection: CardListSelectionState
    /// Closures, because sorting a long list is wasted work outside select mode.
    let shown: () -> [CollectionItem]
    let canSelect: Bool
    @ViewBuilder let actions: () -> Actions

    var body: some ToolbarContent {
        if selection.isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                let shown = shown()
                Button(selection.hasSelectedAll(of: shown) ? "Deselect All" : "Select All") {
                    selection.toggleAll(of: shown)
                }
                .disabled(shown.isEmpty)
            }
            ToolbarItemGroup(placement: .bottomBar, content: actions)
        }
        if #available(iOS 26, *), !selection.isSelecting, canSelect {
            // Otherwise "Select" joins the glass capsule of the symbol buttons beside it.
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        if selection.isSelecting || canSelect {
            selectItem.staysInTopBar()
        }
    }

    /// One item for both states, so the button doesn't move when it changes.
    private var selectItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if selection.isSelecting {
                Button("Done", systemImage: "checkmark") { selection.finish() }.prominentInBar()
            } else {
                Button("Select") { selection.start() }
            }
        }
    }
}

private extension View {
    /// The same blue circle as the checkmark of a sheet.
    @ViewBuilder
    func prominentInBar() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent).buttonBorderShape(.circle)
        }
    }
}

private extension ToolbarContent {
    /// The iPhone Duo would move the checkmark to its side bar but leave the word "Select" on top.
    @ToolbarContentBuilder
    func staysInTopBar() -> some ToolbarContent {
        if #available(iOS 27.1, *) {
            axisBehavior(.horizontalOnly)
        } else {
            self
        }
    }
}

extension View {
    /// Shows the title in the row of the buttons. Select mode shows the selection count instead, and makes room
    /// for the actions by hiding Back and the tab bar.
    func cardListBars(
        title: String, isPushed: Bool = false, _ selection: CardListSelectionState,
        shown: @autoclosure () -> [CollectionItem]
    ) -> some View {
        navigationTitle(selection.navigationTitle(title, for: shown()))
            // Beside a Back button there is no room for the title, so it goes below. It stays there in select mode,
            // because the list would move up without it.
            .toolbarTitleDisplayMode(isPushed ? .large : selection.isSelecting ? .inline : .inlineLarge)
            .hidesTitleRowOnScroll(!selection.isSelecting)
            .navigationBarBackButtonHidden(selection.isSelecting)
            .toolbar(selection.isSelecting ? .hidden : .automatic, for: .tabBar)
            .compressesTabBarFirst(selection.isSelecting)
            .onChange(of: selection.isSelecting) {
                // The keyboard of an open search would cover the actions.
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                )
            }
    }

    /// Scrolling down hides the title and its buttons, and scrolling up brings them back.
    @ViewBuilder
    func hidesTitleRowOnScroll(_ hides: Bool = true) -> some View {
        if #available(iOS 27, *) {
            toolbarMinimizationBehavior(hides ? .onScrollDown : .never, for: .navigationBar)
        } else {
            self
        }
    }

    @ViewBuilder
    private func compressesTabBarFirst(_ compresses: Bool) -> some View {
        if #available(iOS 27.1, *) {
            toolbarVerticalCompressionBehavior(compresses ? .prefersToolbarItems : .automatic)
        } else {
            self
        }
    }
}
