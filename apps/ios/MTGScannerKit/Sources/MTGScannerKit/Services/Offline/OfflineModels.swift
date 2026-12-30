#if DEBUG
  import Foundation

  struct OfflineCatalogRow: Codable, Sendable {
    let id: String
    let name: String
    let set: String
    let collectorNumber: String
    let artist: String
    let year: Int
    /// A promo card or a card from a promo set.
    let promo: Bool
    /// Oversized, memorabilia, token-like and other printings that are rarely scanned.
    let odd: Bool

    enum CodingKeys: String, CodingKey {
      case id, name, set, artist, year, promo, odd
      case collectorNumber = "collector_number"
    }

    /// The full name plus the name of each face.
    var aliases: [String] {
      let faces = name.components(separatedBy: " // ")
      return faces.count > 1 ? [name] + faces : [name]
    }

    func recognizedCard(confident: Bool) -> RecognizedCard {
      RecognizedCard(
        title: name, collectorNumber: collectorNumber,
        notes: confident
          ? "Local match. Review the finish."
          : "Local best guess. Check the printing and finish.",
        setCode: set, scryfallId: id
      )
    }
  }

  /// One recognized line. Coordinates are fractions of the card image with a bottom-left origin.
  struct OfflineTextLine: Codable, Sendable {
    let text: String
    let confidence: Double
    let x: Double
    let y: Double
    let width: Double
    let height: Double
  }

  /// Text from the whole image and from enlarged title and footer regions.
  struct OfflineText: Codable, Sendable {
    var full: [OfflineTextLine] = []
    var title: [OfflineTextLine] = []
    var footer: [OfflineTextLine] = []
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
