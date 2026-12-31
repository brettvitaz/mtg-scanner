import SwiftUI

struct CardMarkSection: View {
    @AppStorage(CardMarkStyle.settingKey) private var style = CardMarkStyle.earmark

    var body: some View {
        Section {
            Picker("Card Marks", selection: $style) {
                ForEach(CardMarkStyle.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("card-mark-style")
        } header: {
            Text("Card Lists")
        } footer: {
            Text("How lists mark accepted (green), rejected (red) and uncertain (orange) cards.")
        }
    }
}
