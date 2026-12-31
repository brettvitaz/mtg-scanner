import SwiftData
import SwiftUI

@MainActor
enum VerificationMarks {
    /// Makes every card count as not verified. Nothing else about the cards changes.
    static func clear(_ items: [CollectionItem], save: () throws -> Void) throws {
        let previous = items.map(\.review)
        for item in items where item.review != nil { item.review = nil }
        do {
            try save()
        } catch {
            for (item, review) in zip(items, previous) { item.review = review }
            throw error
        }
    }
}

private struct ClearVerificationMarks: ViewModifier {
    @Environment(\.modelContext) private var modelContext
    let items: [CollectionItem]
    @Binding var isPresented: Bool
    @State private var failed = false

    func body(content: Content) -> some View {
        let count = items.filter { $0.review != nil }.count
        content
            .alert("Clear verification marks?", isPresented: $isPresented) {
                Button("Clear Marks", role: .destructive, action: clear)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("^[\(count) card](inflect: true) will count as not verified. No cards are deleted.")
            }
            .alert("Could not clear the marks", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your changes could not be saved. Please try again.")
            }
    }

    private func clear() {
        do {
            try VerificationMarks.clear(items, save: modelContext.save)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            failed = true
        }
    }
}

extension View {
    /// Covers cards hidden by a filter too.
    func clearVerificationMarks(on items: [CollectionItem], isPresented: Binding<Bool>) -> some View {
        modifier(ClearVerificationMarks(items: items, isPresented: isPresented))
    }
}
