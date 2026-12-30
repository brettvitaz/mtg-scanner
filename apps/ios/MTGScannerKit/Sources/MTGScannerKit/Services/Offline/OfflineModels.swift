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
    /// Set only when the printing exists in one finish: true for foil, false for nonfoil.
    let foil: Bool?

    enum CodingKeys: String, CodingKey {
      case id, name, set, artist, year, promo, odd, foil
      case collectorNumber = "collector_number"
    }

    /// The full name plus the name of each face.
    var aliases: [String] {
      let faces = name.components(separatedBy: " // ")
      return faces.count > 1 ? [name] + faces : [name]
    }

    func recognizedCard(confident: Bool, foil: Bool?) -> RecognizedCard {
      RecognizedCard(
        title: name, collectorNumber: collectorNumber, foil: foil,
        notes: Self.notes(confident: confident, finishKnown: foil != nil),
        setCode: set, scryfallId: id
      )
    }

    private static func notes(confident: Bool, finishKnown: Bool) -> String {
      switch (confident, finishKnown) {
      case (true, true): "Local match."
      case (true, false): "Local match. Review the finish."
      case (false, true): "Local best guess. Check the printing."
      case (false, false): "Local best guess. Check the printing and finish."
      }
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
    case coveredCard, noCard, repeatedScan
    case missingAssets, invalidAssets, invalidImage, invalidTensor, noCandidates, roiTooLarge

    /// Pictures the station drops without a word. It takes another one when a new card lands.
    static func isDrop(_ error: Error) -> Bool {
      switch error {
      case OfflineError.coveredCard, OfflineError.noCard, OfflineError.repeatedScan: true
      default: false
      }
    }

    var errorDescription: String? {
      switch self {
      case .coveredCard: "The card is lying over another one."
      case .noCard: "The picture shows no readable card."
      case .repeatedScan: "This card was already scanned and has not moved."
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
