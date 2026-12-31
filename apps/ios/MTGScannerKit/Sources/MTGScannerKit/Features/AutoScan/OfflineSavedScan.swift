#if DEBUG
import Foundation
import SwiftData

/// The last card saved from a local scan, as it was saved.
struct OfflineSavedScan {
    /// A push follows the bad landing within seconds. Pushes on the test station took at most 5.
    static let longestPush: TimeInterval = 10

    private let id: UUID
    private let saved: CardItemSnapshot
    private let capturedAt: Date
    private let sessionID: UUID?

    init(id: UUID, item: CollectionItem, capturedAt: Date, sessionID: UUID?) {
        self.id = id
        saved = CardItemSnapshot(item)
        self.capturedAt = capturedAt
        self.sessionID = sessionID
    }

    /// The saved card, if the scan replaces it and nobody has edited, filed or deleted it since.
    /// Another session can have another zoom, which makes a second copy look like the first one lying flatter.
    @MainActor
    func untouchedItem(
        replacedBy scan: OfflineScan, capturedAt later: Date, sessionID: UUID?, in context: ModelContext
    ) -> CollectionItem? {
        guard scan.replaces == id, let sessionID, sessionID == self.sessionID,
              (0...Self.longestPush).contains(later.timeIntervalSince(capturedAt)) else {
            return nil
        }
        let itemID = saved.id
        let matches = try? context.fetch(FetchDescriptor<CollectionItem>(predicate: #Predicate { $0.id == itemID }))
        guard let item = matches?.first, item.collection == nil, item.deck == nil else { return nil }
        let current = CardItemSnapshot(item)
        let isUntouched = current.hasSameInventory(as: saved)
            && current.isPrintingUncertain == saved.isPrintingUncertain
        return isUntouched ? item : nil
    }
}

extension CollectionItem {
    /// Swaps in the card from a better picture and returns the one that stays. It is the same card,
    /// so a printing that was already sure is kept when the better picture leaves it open.
    @MainActor
    func replaced(by better: CollectionItem, in context: ModelContext) -> CollectionItem {
        if better.isPrintingUncertain && !isPrintingUncertain {
            resultScanJPEG = better.resultScanJPEG
            addedAt = better.addedAt
            return self
        }
        context.delete(self)
        context.insert(better)
        return better
    }
}
#endif
