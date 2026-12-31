#if DEBUG
  import Accelerate

  /// A gray picture that can be searched for a smaller one.
  struct OfflineGrayImage {
    let width: Int
    let height: Int
    let values: [Float]

    init(values: [Float], width: Int, height: Int) {
      self.values = values
      self.width = width
      self.height = height
    }

    init(_ source: OfflinePixels, width: Int, height: Int) {
      let rgb = OfflineResize.resize(source, width: width, height: height)
      self.width = width
      self.height = height
      values = stride(from: 0, to: rgb.count, by: 3).map {
        0.299 * Float(rgb[$0]) + 0.587 * Float(rgb[$0 + 1]) + 0.114 * Float(rgb[$0 + 2])
      }
    }

    /// Highest normalized cross-correlation of the template over every position.
    func bestMatch(_ template: OfflineGrayImage) -> Double {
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
