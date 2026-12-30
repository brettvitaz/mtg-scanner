#if DEBUG
  import Foundation

  struct OfflineCatalogRow: Codable, Sendable {
    let id: String
    let name: String
    let set: String
    let collectorNumber: String

    enum CodingKeys: String, CodingKey {
      case id, name, set
      case collectorNumber = "collector_number"
    }

    func matches(name other: String) -> Bool {
      name == other || name.components(separatedBy: " // ").contains(other)
    }

    func recognizedCard() -> RecognizedCard {
      RecognizedCard(
        title: name, collectorNumber: collectorNumber,
        notes: "Offline best guess. Review printing and finish.",
        setCode: set, scryfallId: id
      )
    }
  }

  struct OfflineTextLine: Sendable {
    let text: String
    let confidence: Double
    let x: Double
    let y: Double
    let width: Double
    let height: Double
  }

  struct OfflineMetadata: Decodable {
    let promo: Bool?
    let set: String?
    let setType: String?
    let games: [String]?

    enum CodingKeys: String, CodingKey {
      case promo, set, games
      case setType = "set_type"
    }

    var risky: Bool {
      promo == true || setType == "promo" || set == "plst" || !(games ?? []).contains("paper")
    }
  }

  enum OfflineError: LocalizedError {
    case missingAssets, invalidAssets, invalidImage, invalidTensor, noCandidates, roiTooLarge

    var errorDescription: String? {
      switch self {
      case .missingAssets: "Offline recognition assets are not installed in this debug build."
      case .invalidAssets: "Offline recognition assets failed validation."
      case .invalidImage: "The scan could not be decoded for offline recognition."
      case .invalidTensor: "Offline recognition could not process this scan."
      case .noCandidates: "Offline recognition found no candidates."
      case .roiTooLarge: "Optional OCR region exceeds the debug memory budget."
      }
    }
  }
#endif
