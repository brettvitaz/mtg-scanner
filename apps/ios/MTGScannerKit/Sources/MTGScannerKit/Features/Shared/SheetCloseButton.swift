import SwiftUI

/// The X that closes a sheet without saving. Put it in `.cancellationAction` on the sheet's first page;
/// pushed pages keep the system back button.
///
/// The iPhone Duo's side bar only takes buttons with both a title and a symbol.
struct SheetCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button("Cancel", systemImage: "xmark", action: action)
    }
}
