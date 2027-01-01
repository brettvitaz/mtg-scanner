#if DEBUG
  import Foundation

  /// Finds the small planeswalker mark that List reprints carry in the lower left corner.
  final class OfflineListMark {
    struct Template: Codable {
      let width: Int
      let height: Int
      let pixels: [UInt8]
    }

    /// Scans of real marks score about 0.95 or more; other corners stay below about 0.8.
    static let threshold = 0.85

    private static let cardHeight = 1020.0
    private static let corner = (width: 0.17, top: 0.84)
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
      let corner = OfflineGrayImage(
        region, width: max(1, Int((Double(region.width) * scale).rounded())),
        height: max(1, Int((Double(region.height) * scale).rounded())))
      return templates.map { corner.bestMatch($0) }.max()
    }
  }

  extension OfflinePixels {
    /// A loose crop without most of its margin, which would hide the List mark from the search. The height of the
    /// small print tells the margin above and below, and the leftmost text tells the one on the left. In
    /// millimeters, the small print stands 2.3 above the lower edge of a card that is 88 high.
    func trimmed(around lines: [OfflineTextLine]) throws -> OfflinePixels {
      guard width <= height, let printHeight = OfflineFooter.printHeight(lines),
        let textLeft = lines.filter({ $0.text.count >= 4 }).map(\.x).min()
      else { return self }
      let margin = max(0, (88 * printHeight - 2.3) / (1 - 2 * printHeight))
      let cropHeight = 88 + 2 * margin
      let cropWidth = cropHeight * Double(width) / Double(height)
      // 3 mm stay above and below, and 10 left of the text, because margins can be uneven and text can be missed.
      let top = max(0, margin - 3) / cropHeight
      let left = max(0, textLeft - 10 / cropWidth)
      return try region([left, top, 1, 1 - top])
    }
  }
#endif
