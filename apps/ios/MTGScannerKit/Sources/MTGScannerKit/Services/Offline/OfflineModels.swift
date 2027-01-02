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
    /// True when this printing's foil copies carry the shooting star; see `OfflineFoilStar`.
    var foilStar: Bool?
    /// True for an old-frame foil from another year, which nobody checked for the star.
    var mayHaveFoilStar: Bool?

    enum CodingKeys: String, CodingKey {
      case id, name, set, artist, year, promo, odd, foil
      case collectorNumber = "collector_number"
      case foilStar = "foil_star"
      case mayHaveFoilStar = "may_have_foil_star"
    }

    /// The full name plus the name of each face.
    var aliases: [String] {
      let faces = name.components(separatedBy: " // ")
      return faces.count > 1 ? [name] + faces : [name]
    }

    func recognizedCard(confident: Bool, foil: Bool?, details: OfflineCardDetails?) -> RecognizedCard {
      RecognizedCard(
        title: name, edition: details?.setName, collectorNumber: collectorNumber, foil: foil,
        confidence: confident ? Self.sureConfidence : RecognizedCard.uncertainConfidence,
        notes: Self.notes(confident: confident, finishKnown: foil != nil),
        setCode: details?.setCode ?? set.uppercased(), rarity: details?.rarity, typeLine: details?.typeLine,
        oracleText: details?.oracleText, manaCost: details?.manaCost, power: details?.power,
        toughness: details?.toughness, loyalty: details?.loyalty, defense: details?.defense, scryfallId: id,
        imageUrl: CardArtwork.link(scryfallId: id), setSymbolUrl: CardArtwork.setSymbolLink(setCode: set),
        cardKingdomUrl: details?.cardKingdomLink(foil: foil ?? false),
        cardKingdomFoilUrl: details?.cardKingdomFoilUrl, colorIdentity: details?.colorIdentity
      )
    }

    private static let sureConfidence = 0.99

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
    /// For sideways text, whether it runs down the image and not up. Nil for other text.
    var runsDown: Bool?
  }

  /// Text from the whole image and from enlarged title and footer regions.
  struct OfflineText: Codable, Sendable {
    var full: [OfflineTextLine] = []
    var title: [OfflineTextLine] = []
    var footer: [OfflineTextLine] = []
    /// The small print of a split card's halves, in coordinates of each half. Nil for other cards.
    var halves: [OfflineTextLine]?

    /// Every line read on the card. The enlarged title comes last, because it repeats the top of the card.
    var topToBottom: [String] { (full.sorted { $0.y > $1.y } + title).map(\.text) }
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

    /// Errors in the app's own files, which a second try can't get past.
    static func isBuildFault(_ error: Error) -> Bool {
      switch error {
      case OfflineError.missingAssets, OfflineError.invalidAssets: true
      default: false
      }
    }

    var errorDescription: String? {
      switch self {
      case .coveredCard: "The card is lying over another one."
      case .noCard: "The picture shows no readable card."
      case .repeatedScan: "This card was already scanned and has not moved."
      case .missingAssets: "The card data is missing from this copy of the app."
      case .invalidAssets: "The card data in this copy of the app is damaged."
      case .invalidImage: "The scan could not be decoded for offline recognition."
      case .invalidTensor: "Offline recognition could not process this scan."
      case .noCandidates: "Offline recognition found no candidates."
      case .roiTooLarge: "Optional OCR region exceeds the debug memory budget."
      }
    }
  }
