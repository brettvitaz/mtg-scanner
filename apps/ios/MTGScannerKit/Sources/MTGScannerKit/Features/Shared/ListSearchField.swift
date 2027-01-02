import SwiftUI

struct ListSearchField: View {
    @Binding var text: String
    var prompt: String = "Search by title or set"
    var focusesOnAppear = true

    @FocusState private var focused: Bool
    @State private var hasAppeared = false

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(Color.dsTextSecondary)
            TextField(prompt, text: $text)
                .autocorrectionDisabled(true)
                .font(.geist(.body))
                .foregroundStyle(Color.dsTextPrimary)
                .focused($focused)
                .onSubmit { focused = false }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.dsTextSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, Spacing.sm)
        .padding(.horizontal, Spacing.md)
        .background(Color.dsSurface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.dsBorder, lineWidth: 1)
        )
        .padding(.horizontal, Spacing.lg)
        .padding(.vertical, Spacing.sm)
        .background(Color.dsBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.dsBorder).frame(height: 0.5)
        }
        .onAppear {
            // Coming back from a pushed page is not a new search, so the keyboard stays down.
            if focusesOnAppear, !hasAppeared { focused = true }
            hasAppeared = true
        }
    }
}

/// Opens the search field of a list, and closes it again with an empty search.
struct ListSearchButton: View {
    /// Before iOS 27 the title of a card list doesn't shrink, so there is no room beside it for this button.
    static var isInCardListMenu: Bool {
        if #available(iOS 27, *) { false } else { true }
    }

    @Binding var isSearching: Bool
    @Binding var text: String

    var body: some View {
        Button(isSearching ? "Close search" : "Search", systemImage: isSearching ? "xmark" : "magnifyingglass") {
            withAnimation(.smooth(duration: 0.2)) {
                isSearching.toggle()
                if !isSearching { text = "" }
            }
        }
    }
}
