import Foundation
import SwiftData

@MainActor
enum ResultCorrectionSave {
    static func toggleFoil(items: [CollectionItem], context: ModelContext, baseURL: String,
                           commit: (() throws -> Void)? = nil) throws {
        try change(items, context: context, baseURL: baseURL, commit: commit) { $0.toggleFoilUnconditionally() }
    }

    static func setFinish(_ finish: CardFinish, of item: CollectionItem, context: ModelContext, baseURL: String,
                          commit: (() throws -> Void)? = nil) throws {
        try change([item], context: context, baseURL: baseURL, commit: commit) { $0.setFinish(finish) }
    }

    private static func change(_ items: [CollectionItem], context: ModelContext, baseURL: String,
                               commit: (() throws -> Void)?, by change: (CollectionItem) -> Void) throws {
        try context.save()
        let snapshots = items.map(CardItemSnapshot.init)
        let autosave = context.autosaveEnabled
        context.autosaveEnabled = false
        defer { context.autosaveEnabled = autosave }
        do {
            for item in items {
                let previous = FeedbackIdentification(item)
                change(item)
                try RecognitionFeedbackEvent.capture(item: item, previous: previous, context: context, baseURL: baseURL)
            }
            try (commit ?? { try context.save() })()
        } catch {
            context.rollback()
            for (item, snapshot) in zip(items, snapshots) { snapshot.restoreValues(on: item) }
            throw error
        }
    }
}
