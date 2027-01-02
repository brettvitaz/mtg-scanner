import Foundation
import SwiftData

@MainActor
enum ResultCorrectionSave {
    static func toggleFoil(items: [CollectionItem], context: ModelContext, commit: (() throws -> Void)? = nil) throws {
        try change(items, context: context, commit: commit) { $0.toggleFoilUnconditionally() }
    }

    static func setFinish(_ finish: CardFinish, of item: CollectionItem, context: ModelContext,
                          commit: (() throws -> Void)? = nil) throws {
        try change([item], context: context, commit: commit) { $0.setFinish(finish) }
    }

    private static func change(_ items: [CollectionItem], context: ModelContext, commit: (() throws -> Void)?,
                               by change: (CollectionItem) -> Void) throws {
        try context.save()
        let snapshots = items.map(CardItemSnapshot.init)
        let autosave = context.autosaveEnabled
        context.autosaveEnabled = false
        defer { context.autosaveEnabled = autosave }
        do {
            for item in items { change(item) }
            try (commit ?? { try context.save() })()
        } catch {
            context.rollback()
            for (item, snapshot) in zip(items, snapshots) { snapshot.restoreValues(on: item) }
            throw error
        }
    }
}
