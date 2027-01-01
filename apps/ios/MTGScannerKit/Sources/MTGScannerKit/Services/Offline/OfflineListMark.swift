#if DEBUG
  import Foundation

  /// Finds the small planeswalker mark that List reprints carry in the lower left corner.
  final class OfflineListMark {
    struct Template: Codable {
      let width: Int
      let height: Int
      let pixels: [UInt8]
    }

    struct Reading: Equatable {
      let score: Double
      /// Whether a margin was left out of the search. Its size is estimated, so a false mark is likelier.
      var isLoose = false

      var isSeen: Bool { score >= OfflineListMark.threshold }
      /// Busy artwork can score just above the threshold.
      var isUnclear: Bool { isLoose && isSeen && score < 0.9 }
    }

    /// Scans of real marks score about 0.95 or more; other corners stay below about 0.8.
    static let threshold = 0.85

    private static let cardHeight = 1020.0
    private static let corner = (width: 0.17, top: 0.84)
    /// How much of a loose crop is searched, in millimeters from the trimmed corner.
    private static let looseCorner = 14.0
    private static let scales = [0.75, 0.8, 0.85, 0.9, 0.95, 1, 1.05, 1.1]
    private let templates: [OfflineGrayImage]

    init(template: Template) throws {
      guard template.width > 0, template.height > 0,
        template.pixels.count == template.width * template.height
      else { throw OfflineError.invalidAssets }
      let source = OfflinePixels(
        rgba: template.pixels.flatMap { [$0, $0, $0, 255] }, width: template.width, height: template.height)
      templates = Self.scales.map { scale in
        OfflineGrayImage(
          source, width: Int((Double(template.width) * scale).rounded()),
          height: Int((Double(template.height) * scale).rounded()))
      }
    }

    /// The best match from 0 to 1, or nil for a sideways crop. Half of a split card needs the whole card's height,
    /// because the mark has the same printed size there.
    func score(_ card: OfflinePixels, cardHeight: Int? = nil) throws -> Double? {
      guard card.width <= card.height else { return nil }
      let scale = Self.cardHeight / Double(cardHeight ?? card.height)
      let region = try card.region([0, Self.corner.top, Self.corner.width, 1])
      return match(region, horizontal: scale, vertical: scale)
    }

    /// The best match in a crop that can be loose, going by the lines of text in it.
    func reading(_ card: OfflinePixels, around lines: [OfflineTextLine]) throws -> Reading? {
      guard card.width <= card.height, let margin = LooseMargin(card, lines: lines) else {
        return try score(card).map { Reading(score: $0) }
      }
      let bottom = 1 - margin.below
      let region = try card.region([
        margin.left, bottom - Self.looseCorner / margin.cropHeight,
        min(1, margin.left + Self.looseCorner / margin.cropWidth), bottom
      ])
      // Uneven margins leave the card stretched in the crop, so each side gets its own scale.
      let perMillimeter = Self.cardHeight / 88
      return match(
        region, horizontal: perMillimeter * margin.cropWidth / Double(card.width),
        vertical: perMillimeter * margin.cropHeight / Double(card.height)
      ).map { Reading(score: $0, isLoose: true) }
    }

    private func match(_ region: OfflinePixels, horizontal: Double, vertical: Double) -> Double? {
      let corner = OfflineGrayImage(
        region, width: max(1, Int((Double(region.width) * horizontal).rounded())),
        height: max(1, Int((Double(region.height) * vertical).rounded())))
      return templates.map { corner.bestMatch($0) }.max()
    }
  }

  /// The margin to leave out of a loose crop, which would hide the List mark from the search.
  private struct LooseMargin {
    /// The size of the whole crop in millimeters.
    let cropWidth: Double
    let cropHeight: Double
    /// Fractions of the crop.
    let left: Double
    let below: Double

    /// Nil if there is nothing to trim. The small print stands 2.3 mm above the lower edge of an 88 mm high card, and
    /// the text is about 55 mm wide.
    init?(_ card: OfflinePixels, lines: [OfflineTextLine]) {
      let text = lines.filter { $0.text.count >= 4 }
      guard let printHeight = OfflineFooter.printHeight(lines), let textLeft = text.map(\.x).min(),
        let textRight = text.map({ $0.x + $0.width }).max(), textRight > textLeft
      else { return nil }
      let margin = max(0, (88 * printHeight - 2.3) / (1 - 2 * printHeight))
      cropHeight = 88 + 2 * margin
      // Short lines make the crop look too wide, so its shape limits this.
      let shapeWidth = cropHeight * Double(card.width) / Double(card.height)
      cropWidth = min(max(55 / (textRight - textLeft), 63), 1.35 * shapeWidth, 110)
      // 3 mm stay below, and 10 left of the text, because margins can be uneven and text can be missed.
      below = max(0, margin - 3) / cropHeight
      left = max(0, textLeft - 10 / cropWidth)
      guard left > 0 || below > 0 else { return nil }
    }
  }
#endif
