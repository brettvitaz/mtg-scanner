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

    /// Subtracts the local average, so only fine details are left. The picture loses `radius` on every side.
    func removingShading(radius: Int) -> OfflineGrayImage {
      let span = 2 * radius + 1
      let average = vDSP.convolve(
        values, rowCount: height, columnCount: width,
        withKernel: [Float](repeating: 1 / Float(span * span), count: span * span),
        kernelRowCount: span, kernelColumnCount: span)
      let detail = (radius..<height - radius).flatMap { row in
        (radius..<width - radius).map { column -> Float in
          let index = row * width + column
          return values[index] - average[index]
        }
      }
      return OfflineGrayImage(values: detail, width: width - 2 * radius, height: height - 2 * radius)
    }

    /// Brightens then darkens every neighborhood, which wipes out dark lines such as printed text.
    func removingThinDarkLines(size: Int) throws -> OfflineGrayImage {
      var input = values
      var brightest = values
      var output = values
      let kernel = vImagePixelCount(size)
      let rowBytes = width * MemoryLayout<Float>.stride
      let error = input.withUnsafeMutableBytes { input in
        brightest.withUnsafeMutableBytes { brightest in
          output.withUnsafeMutableBytes { output in
            let buffer = { (bytes: UnsafeMutableRawBufferPointer) in
              vImage_Buffer(
                data: bytes.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width),
                rowBytes: rowBytes)
            }
            var from = buffer(input), middle = buffer(brightest), into = buffer(output)
            let flags = vImage_Flags(kvImageNoFlags)
            let error = vImageMax_PlanarF(&from, &middle, nil, 0, 0, kernel, kernel, flags)
            guard error == kvImageNoError else { return error }
            return vImageMin_PlanarF(&middle, &into, nil, 0, 0, kernel, kernel, flags)
          }
        }
      }
      guard error == kvImageNoError else { throw OfflineError.invalidImage }
      return OfflineGrayImage(values: output, width: width, height: height)
    }

    /// Half the size, each value the average of four.
    func halved() -> OfflineGrayImage {
      let half = (width: width / 2, height: height / 2)
      let averages = (0..<half.height).flatMap { row in
        (0..<half.width).map { column -> Float in
          let index = 2 * row * width + 2 * column
          return (values[index] + values[index + 1] + values[index + width] + values[index + width + 1]) / 4
        }
      }
      return OfflineGrayImage(values: averages, width: half.width, height: half.height)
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
