import Foundation
import SwiftData

@MainActor
@Observable
final class CardEditDraft {
    var printing: CardPrinting
    var isFoil: Bool
    /// Counts only while `isFoil` is true.
    var isEtched: Bool
    var errorMessage: String?
    private let startingPrinting: CardPrinting
    private var startingFinish: CardFinish
    private var isFoilAssumed: Bool
    private let commit: (() throws -> Void)?
    private let treatments: FoilTreatments

    init(card: RecognizedCard, printing: CardPrinting? = nil, treatments: FoilTreatments = .bundled,
         commit: (() throws -> Void)? = nil) {
        self.commit = commit
        self.treatments = treatments
        isEtched = card.isEtched
        isFoilAssumed = card.isFoilAssumed
        let initialPrinting = printing ?? CardPrinting(card: card)
        self.printing = initialPrinting
        let initialFoil = initialPrinting.isFoilOnly
            || (!initialPrinting.isNonFoilOnly && (card.foil ?? false))
        self.isFoil = initialFoil
        startingPrinting = initialPrinting
        startingFinish = CardFinish(isFoil: initialFoil, isEtched: card.isEtched)
    }

    /// Whether the card or its finish differs from what the editor opened with.
    var hasChanges: Bool { !isStartingPrinting || finish != startingFinish }

    private var isStartingPrinting: Bool {
        if let id = startingPrinting.scryfallId { return printing.scryfallId == id }
        var start = startingPrinting
        start.finishes = printing.finishes
        return printing == start
    }

    /// Whether this foil copy can be either ordinary foil or etched.
    /// A saved choice stays when the card data doesn't list it.
    var hasEtchedChoice: Bool {
        isFoil && (isEtched || treatments.hasEtchedChoice(scryfallId: printing.scryfallId))
    }

    var finish: CardFinish { CardFinish(isFoil: isFoil, isEtched: isEtched) }

    /// The finish to start with when another card is chosen.
    var finishToKeep: CardFinish { isFoilAssumed && finish == .foil ? .nonFoil : finish }

    private var foilToKeep: Bool { finishToKeep != .nonFoil }

    /// Changes only the printing. Foil goes along if it is known, not if it came from the old printing.
    func correct(to printing: CardPrinting) {
        if printing.scryfallId != nil && printing.scryfallId == self.printing.scryfallId {
            show(printing, foil: isFoil)
        } else {
            select(printing, foil: foilToKeep)
        }
    }

    func select(_ printing: CardPrinting, foil: Bool) {
        isEtched = false
        show(printing, foil: foil)
        if !printing.isFoilOnly { isFoilAssumed = false }
    }

    func select(_ printing: CardPrinting, finish: CardFinish) {
        select(printing, foil: finish != .nonFoil)
        isEtched = finish == .etched
    }

    private func show(_ printing: CardPrinting, foil: Bool) {
        if printing.isFoilOnly { isFoilAssumed = !foilToKeep }
        self.printing = printing
        isFoil = printing.isFoilOnly || (!printing.isNonFoilOnly && foil)
    }

    /// Corrects a finish that the printing doesn't come in.
    func loadFinishes(_ finishes: (_ name: String, _ scryfallId: String?) async -> String?) async {
        let current = printing
        guard current.finishes == nil,
              let finishes = await finishes(current.name, current.scryfallId),
              printing == current else { return }
        let hadChanges = hasChanges
        printing.finishes = finishes
        show(printing, foil: isFoil)
        // The correction is the app's, not a change to ask about.
        if !hadChanges { startingFinish = finish }
    }

    func duplicates(for item: CollectionItem) -> [CollectionItem] {
        let siblings = item.collection?.items ?? item.deck?.items ?? []
        let candidate = CollectionItem(from: printing, foil: isFoil, quantity: item.quantity)
        candidate.isEtched = finish == .etched
        return siblings.filter { $0.id != item.id && $0.matches(candidate) }
    }

    func save(item: CollectionItem, context: ModelContext, merge: Bool,
              feedbackBaseURL: String = AppConfig.defaultAPIBaseURL, commit: (() throws -> Void)? = nil) -> Bool {
        let matches = duplicates(for: item)
        guard matches.isEmpty || merge else { return false }
        let snapshot = CardItemSnapshot(item)
        let collectionDate = item.collection?.updatedAt
        let deckDate = item.deck?.updatedAt
        let autosave = context.autosaveEnabled
        context.autosaveEnabled = false
        defer { context.autosaveEnabled = autosave }
        do {
            try context.save()
            let previous = FeedbackIdentification(item)
            item.apply(printing: printing, finish: finish)
            item.isFoilAssumed = finish == .foil && isFoilAssumed
            if item.isInResults { item.review = .accepted }
            for match in matches {
                item.quantity += match.quantity
                context.delete(match)
            }
            try RecognitionFeedbackEvent.capture(item: item, previous: previous,
                                                  context: context, baseURL: feedbackBaseURL)
            item.collection?.updatedAt = Date()
            item.deck?.updatedAt = Date()
            try (commit ?? self.commit ?? { try context.save() })()
            return true
        } catch {
            context.rollback()
            snapshot.restoreValues(on: item)
            if let collectionDate { item.collection?.updatedAt = collectionDate }
            if let deckDate { item.deck?.updatedAt = deckDate }
            errorMessage = "Could not save changes. Please try again."
            return false
        }
    }
}

extension CardPrinting {
    init(card: RecognizedCard) {
        self.init(
            name: card.title ?? "Unknown card", setCode: card.setCode ?? "",
            setName: card.edition, collectorNumber: card.collectorNumber, rarity: card.rarity,
            typeLine: card.typeLine, oracleText: card.oracleText, manaCost: card.manaCost,
            power: card.power, toughness: card.toughness, loyalty: card.loyalty, defense: card.defense,
            scryfallId: card.scryfallId, imageUrl: card.imageUrl, setSymbolUrl: card.setSymbolUrl,
            cardKingdomUrl: card.cardKingdomUrl, cardKingdomFoilUrl: card.cardKingdomFoilUrl,
            colorIdentity: card.colorIdentity, finishes: nil
        )
    }
}

extension CollectionItem {
    func apply(printing: CardPrinting, finish: CardFinish) {
        let foil = finish != .nonFoil
        let request = PriceFetchRequest(item: self)
        title = printing.name
        edition = printing.setName ?? printing.setCode
        setCode = printing.setCode
        collectorNumber = printing.collectorNumber
        self.foil = foil
        isEtched = finish == .etched
        isFoilAssumed = false
        scryfallId = printing.scryfallId
        imageUrl = printing.imageUrl
        setSymbolUrl = printing.setSymbolUrl
        cardKingdomUrl = foil ? (printing.cardKingdomFoilUrl ?? printing.cardKingdomUrl) : printing.cardKingdomUrl
        colorIdentity = printing.colorIdentity
        isPrintingUncertain = false
        applyRules(from: printing)
        if !request.matches(self) {
            clearPrices()
        }
    }

    private func applyRules(from printing: CardPrinting) {
        rarity = printing.rarity
        typeLine = printing.typeLine
        oracleText = printing.oracleText
        manaCost = printing.manaCost
        power = printing.power
        toughness = printing.toughness
        loyalty = printing.loyalty
        defense = printing.defense
    }
}
