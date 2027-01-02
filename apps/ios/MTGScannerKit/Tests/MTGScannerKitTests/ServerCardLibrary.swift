import Foundation
import SwiftData

// Exact stored fields from the last schema with server corrections, retained to exercise migration.
enum ServerCardLibrary {
    @Model
    final class CollectionItem {
        var id: UUID
        var title: String
        var edition: String
        var setCode: String?
        var collectorNumber: String?
        var foil: Bool
        var rarity: String?
        var typeLine: String?
        var oracleText: String?
        var manaCost: String?
        var power: String?
        var toughness: String?
        var loyalty: String?
        var defense: String?
        var scryfallId: String?
        var imageUrl: String?
        var setSymbolUrl: String?
        var cardKingdomUrl: String?
        var colorIdentity: String?
        var priceRetail: String?
        var priceBuy: String?
        var qtyBuying: Int?
        var addedAt: Date
        var quantity: Int
        @Attribute(.externalStorage) var resultScanJPEG: Data?
        var originalRecognition: Data?
        var isPrintingUncertain: Bool = false
        var isNameUncertain: Bool = false
        var printingConfidence: Double?
        var isFoilAssumed: Bool = false
        var reviewStatus: String?

        @Relationship(inverse: \CardCollection.items)
        var collection: CardCollection?

        @Relationship(inverse: \Deck.items)
        var deck: Deck?

        init(title: String, quantity: Int) {
            id = UUID()
            self.title = title
            edition = "Magic 2010"
            foil = false
            addedAt = Date()
            self.quantity = quantity
        }

    }

    @Model
    final class CardCollection {
        var id: UUID
        var name: String
        @Relationship(deleteRule: .cascade)
        var items: [CollectionItem]
        var createdAt: Date
        var updatedAt: Date

        init(name: String) {
            self.id = UUID()
            self.name = name
            self.items = []
            self.createdAt = Date()
            self.updatedAt = Date()
        }
    }

    @Model
    final class Deck {
        var id: UUID
        var name: String
        @Relationship(deleteRule: .cascade)
        var items: [CollectionItem]
        var createdAt: Date
        var updatedAt: Date

        init(name: String) {
            self.id = UUID()
            self.name = name
            self.items = []
            self.createdAt = Date()
            self.updatedAt = Date()
        }
    }

    @Model
    final class RecognitionFeedbackEvent {
        var id: UUID
        var createdAt: Date
        var baseURL: String
        var originalRecognition: Data
        var previousIdentification: Data
        var correctedIdentification: Data
        @Attribute(.externalStorage) var scanJPEG: Data

        init(scanJPEG: Data) {
            id = UUID()
            createdAt = Date()
            baseURL = "http://localhost"
            originalRecognition = Data()
            previousIdentification = Data()
            correctedIdentification = Data()
            self.scanJPEG = scanJPEG
        }
    }
}
