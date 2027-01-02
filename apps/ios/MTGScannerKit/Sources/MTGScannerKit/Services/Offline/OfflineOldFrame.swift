import Foundation

  /// Tells Revised (3rd Edition) from Unlimited. Neither prints a year, and often only the frame differs: the
  /// Unlimited picture is narrower, and its text stands higher.
  ///
  /// The average picture of each edition is laid over the card. The one whose lines fit better shows the edition, and
  /// the place where it fits shows where the card's border is.
  enum OfflineOldFrame {
    struct Reading: Codable, Equatable, Sendable {
      /// How well the lines of the better edition fit, up to 1.
      let fit: Double
      /// How much better Revised fits than Unlimited. Negative when Unlimited fits better.
      let lead: Double
      /// The brightness of the darkest of the four borders, up to 255.
      let border: Double

      /// Of the older cards that print no year, only Unlimited and Revised have a white border, and Unlimited fits
      /// Revised badly. On a light table the border of a black-bordered card can be measured beside the card and
      /// look light, but then its lines fit Unlimited better too.
      var isWhiteBordered: Bool { fit >= 0.65 && lead >= 0 && border >= 110 }
      var isRevised: Bool { isWhiteBordered && lead >= 0.05 }
    }

    /// Nil for a sideways crop.
    static func read(_ card: OfflinePixels) -> Reading? {
      guard card.width <= card.height, let shared, let unlimited, let revised else { return nil }
      let size = OfflineFrameLines.size
      let gray = OfflineGrayImage(card, width: size.width, height: size.height)
      let detail = gray.logarithmic()
      var place = shared.coarse.start(on: OfflineFrameLines.Slopes(detail, sigma: 3))
      place = shared.coarse.fit(OfflineFrameLines.Slopes(detail, sigma: 3), from: place).place
      place = shared.fine.fit(OfflineFrameLines.Slopes(detail, sigma: 1.5), from: place).place
      let slopes = OfflineFrameLines.Slopes(detail, sigma: 1)
      let first = unlimited.fit(slopes, from: place), second = revised.fit(slopes, from: place)
      return Reading(
        fit: max(first.score, second.score), lead: second.score - first.score, border: border(of: gray, at: place))
    }

    /// Measured between the card's edge and the thin line around the frame.
    private static func border(of gray: OfflineGrayImage, at place: OfflineFrameLines.Place) -> Double {
      let sides: [(Double) -> (Double, Double)] = [
        { (6, 25 + 290 * $0) }, { (238, 25 + 290 * $0) }, { (20 + 204 * $0, 7) }, { (20 + 204 * $0, 333) }
      ]
      return sides.map { side in
        let values = (0..<60).map { step in
          let point = side(Double(step) / 59)
          return Double(gray.value(at: place.moved(x: point.0, y: point.1)))
        }
        return values.sorted()[30]
      }.min() ?? 0
    }

    private static let shared = lines(of: [unlimitedPicture, revisedPicture]).map { both in
      (coarse: OfflineFrameLines(both, sigma: 3, share: 0.2, step: 6),
       fine: OfflineFrameLines(both, sigma: 1.5, share: 0.2, step: 3))
    }
    private static let unlimited = lines(of: [unlimitedPicture]).map {
      OfflineFrameLines($0, sigma: 1, share: 0.15, step: 2)
    }
    private static let revised = lines(of: [revisedPicture]).map {
      OfflineFrameLines($0, sigma: 1, share: 0.15, step: 2)
    }

    private static func lines(of pictures: [String]) -> [OfflineGrayImage]? {
      let images = pictures.compactMap { Data(base64Encoded: $0) }.compactMap(OfflineGrayImage.init(jpeg:))
      return images.count == pictures.count ? images.map { $0.logarithmic() } : nil
    }

    // The averages of the 257 published cards that are in both editions, 244 by 340 pixels.
    static let unlimitedPicture = """
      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
      """
    static let revisedPicture = """
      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\
      bMnzo5s2OKOZG24oonVt6z//2Q==
      """
  }
