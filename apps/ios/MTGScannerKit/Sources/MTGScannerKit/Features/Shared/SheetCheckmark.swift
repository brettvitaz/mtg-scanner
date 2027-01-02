import SwiftUI

/// The prominent checkmark that keeps what a sheet changed, at the top right.
struct SheetCheckmark: ToolbarContent {
    /// The name for VoiceOver, such as "Save" or "Done".
    let title: String
    let identifier: String
    let action: () -> Void

    var body: some ToolbarContent {
        if #available(iOS 27, *) {
            // Keeps the button in sight when the bar runs out of room.
            ToolbarItem(placement: .topBarPinnedTrailing) { button.buttonStyle(.glassProminent) }
        } else if #available(iOS 26, *) {
            ToolbarItem(placement: .confirmationAction) { button.buttonStyle(.glassProminent) }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                button.buttonStyle(.borderedProminent).buttonBorderShape(.circle)
            }
        }
    }

    private var button: some View {
        Button(title, systemImage: "checkmark", action: action).accessibilityIdentifier(identifier)
    }
}
