#if DEBUG
  import Accelerate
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
    private let templates: [GrayImage]

    init(template: Template) throws {
      guard template.width > 0, template.height > 0,
        template.pixels.count == template.width * template.height
      else { throw OfflineError.invalidAssets }
      let source = OfflinePixels(
        rgba: template.pixels.flatMap { [$0, $0, $0, 255] }, width: template.width, height: template.height)
      templates = Self.scales.map { scale in
        GrayImage(
          source, width: Int((Double(template.width) * scale).rounded()),
          height: Int((Double(template.height) * scale).rounded()))
      }
    }

    /// The best match from 0 to 1, or nil for a sideways crop.
    func score(_ card: OfflinePixels) throws -> Double? {
      guard card.width <= card.height else { return nil }
      let scale = Self.cardHeight / Double(card.height)
      let region = try card.region([0, Self.corner.top, Self.corner.width, 1])
      let corner = GrayImage(
        region, width: max(1, Int((Double(region.width) * scale).rounded())),
        height: max(1, Int((Double(region.height) * scale).rounded())))
      return templates.map { corner.bestMatch($0) }.max()
    }
  }

  private struct GrayImage {
    let width: Int
    let height: Int
    let values: [Float]

    init(_ source: OfflinePixels, width: Int, height: Int) {
      let rgb = OfflineResize.resize(source, width: width, height: height)
      self.width = width
      self.height = height
      values = stride(from: 0, to: rgb.count, by: 3).map {
        0.299 * Float(rgb[$0]) + 0.587 * Float(rgb[$0 + 1]) + 0.114 * Float(rgb[$0 + 2])
      }
    }

    /// Highest normalized cross-correlation of the template over every position.
    func bestMatch(_ template: GrayImage) -> Double {
      guard template.width <= width, template.height <= height else { return 0 }
      let count = Float(template.values.count)
      let pattern = vDSP.add(-vDSP.mean(template.values), template.values)
      let patternEnergy = vDSP.sumOfSquares(pattern)
      var best: Float = 0
      var window = [Float](repeating: 0, count: template.values.count)
      for top in 0...(height - template.height) {
        for left in 0...(width - template.width) {
          copyWindow(&window, left: left, top: top, width: template.width)
          let sum = vDSP.sum(window)
          let energy = vDSP.sumOfSquares(window) - sum * sum / count
          guard energy > count else { continue }
          best = max(best, vDSP.dot(window, pattern) / (energy * patternEnergy).squareRoot())
        }
      }
      return Double(best)
    }

    private func copyWindow(_ window: inout [Float], left: Int, top: Int, width windowWidth: Int) {
      let rows = window.count / windowWidth
      window.withUnsafeMutableBufferPointer { output in
        values.withUnsafeBufferPointer { input in
          guard let destination = output.baseAddress, let source = input.baseAddress else { return }
          vDSP_mmov(
            source + top * width + left, destination, vDSP_Length(windowWidth), vDSP_Length(rows),
            vDSP_Length(width), vDSP_Length(windowWidth))
        }
      }
    }
  }
#endif
