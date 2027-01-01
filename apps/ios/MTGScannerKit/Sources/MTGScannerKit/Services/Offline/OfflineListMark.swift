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
    /// A very loose crop without most of its margin. In millimeters, the small print stands 2.3 above the lower edge
    /// of an 88 by 63 card, so its height in the crop tells the margin. 3 mm stay, because margins can be uneven.
    func trimmed(printHeight: Double?) throws -> OfflinePixels {
      guard let printHeight, printHeight >= 0.07, width <= height else { return self }
      let margin = (88 * printHeight - 2.3) / (1 - 2 * printHeight)
      let left = (margin - 3) / (63 + 2 * margin)
      let top = (margin - 3) / (88 + 2 * margin)
      return try region([left, top, 1 - left, 1 - top])
    }
  }
#endif
