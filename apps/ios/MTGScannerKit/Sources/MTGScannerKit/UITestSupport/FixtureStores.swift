#if DEBUG
import SwiftData

/// Keeps fixture stores for as long as the app runs, as the real store does.
///
/// UI tests replace one route with another in a running app. A list's price task can read its query just after
/// the list is gone, and SwiftData stops the app when the store is gone too.
@MainActor
enum FixtureStores {
    private static var kept: [ModelContainer] = []

    @discardableResult
    static func keep(_ container: ModelContainer) -> ModelContainer {
        kept.append(container)
        return container
    }
}
#endif
