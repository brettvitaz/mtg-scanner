import SwiftUI

extension View {
    /// Keeps a prominent button below a scrolling view, over a fade instead of a filled bar.
    /// Leave `content` without a background: a filled one runs under the iPhone Duo's side bar.
    /// Plain text or icon buttons need their own background, because rows show through the fade.
    @ViewBuilder
    func bottomBar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 26, *) {
            // The automatic style draws a full-width slab on iOS 27, so ask for the fade.
            safeAreaBar(edge: .bottom, content: content)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom) {
                content().background(.bar, ignoresSafeAreaEdges: .bottom)
            }
        }
    }
}
