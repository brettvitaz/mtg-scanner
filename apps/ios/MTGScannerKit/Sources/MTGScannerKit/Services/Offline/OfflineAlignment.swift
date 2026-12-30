#if DEBUG
  import Accelerate

  /// Lines up two pictures of the same card with a perspective transform of eight numbers.
  /// Coordinates run from the picture's center in units of 256 pixels.
  enum OfflineAlignment {
    private static let width = OfflineSameScan.width
    private static let height = OfflineSameScan.height

    /// Both crops frame the card, so they already nearly line up. Refine from blurred to sharp.
    static func transform(moving picture: [Float], onto earlier: [Float]) -> [Double]? {
      var transform = [1.0, 0, 0, 0, 1, 0, 0, 0]
      for (sigma, step, rounds) in [(Float(8), 6, 12), (3, 4, 10), (1, 3, 8)] {
        let target = blur(earlier, sigma: sigma), moving = blur(picture, sigma: sigma)
        for _ in 0..<rounds {
          guard let change = refine(&transform, target: target, moving: moving, step: step) else { return nil }
          if change < 0.01 { break }
        }
      }
      return transform
    }

    /// One Gauss-Newton step on the card's inner area, with brightness and contrast free.
    /// Returns how far the card's corners moved, in pixels.
    private static func refine(
      _ transform: inout [Double], target: [Float], moving: [Float], step: Int
    ) -> Double? {
      let size = 10
      var normal = [Double](repeating: 0, count: size * size)
      var right = [Double](repeating: 0, count: size)
      var row = [Double](repeating: 0, count: size)
      var count = 0
      for y in stride(from: 60, to: 660, by: step) {
        for x in stride(from: 45, to: 467, by: step) {
          let u = Double(x - width / 2) / 256, v = Double(y - height / 2) / 256
          let depth = transform[6] * u + transform[7] * v + 1
          let px = (transform[0] * u + transform[1] * v + transform[2]) / depth
          let py = (transform[3] * u + transform[4] * v + transform[5]) / depth
          let sx = px * 256 + Double(width / 2), sy = py * 256 + Double(height / 2)
          guard sx >= 1, sy >= 1, sx < Double(width - 2), sy < Double(height - 2) else { continue }
          let column = Int(sx), line = Int(sy), start = line * width + column
          let fx = sx - Double(column), fy = sy - Double(line)
          let a = Double(moving[start]), b = Double(moving[start + 1])
          let c = Double(moving[start + width]), d = Double(moving[start + width + 1])
          let value = (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy
          let gx = ((b - a) * (1 - fy) + (d - c) * fy) * 256 / depth
          let gy = ((c - a) * (1 - fx) + (d - b) * fx) * 256 / depth
          let slide = -(gx * px + gy * py)
          row[0] = gx * u; row[1] = gx * v; row[2] = gx
          row[3] = gy * u; row[4] = gy * v; row[5] = gy
          row[6] = slide * u; row[7] = slide * v
          row[8] = -Double(target[y * width + x]); row[9] = -1
          for i in 0..<size {
            for j in i..<size { normal[i * size + j] += row[i] * row[j] }
            right[i] -= row[i] * value
          }
          count += 1
        }
      }
      guard count > 1_000, let delta = solve(normal, right, size: size) else { return nil }
      for i in 0..<8 { transform[i] += delta[i] }
      let worst = delta[0..<6].map(abs).reduce(0, +) + abs(delta[6]) + abs(delta[7])
      return worst.isFinite && worst < 2 ? worst * 256 : nil
    }

    /// Cholesky solution of the symmetric system whose upper half is `upper`.
    private static func solve(_ upper: [Double], _ right: [Double], size: Int) -> [Double]? {
      var lower = [Double](repeating: 0, count: size * size), result = right
      for i in 0..<size {
        for j in 0...i {
          var sum = upper[j * size + i]
          for k in 0..<j { sum -= lower[i * size + k] * lower[j * size + k] }
          if i == j {
            guard sum > 1e-9 else { return nil }
            lower[i * size + i] = sum.squareRoot()
          } else {
            lower[i * size + j] = sum / lower[j * size + j]
          }
        }
      }
      for i in 0..<size {
        for k in 0..<i { result[i] -= lower[i * size + k] * result[k] }
        result[i] /= lower[i * size + i]
      }
      for i in (0..<size).reversed() {
        for k in Swift.min(i + 1, size)..<size { result[i] -= lower[k * size + i] * result[k] }
        result[i] /= lower[i * size + i]
      }
      return result
    }

    static func blur(_ pixels: [Float], sigma: Float) -> [Float] {
      let radius = Int(sigma * 3)
      var kernel = (-radius...radius).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
      kernel = vDSP.divide(kernel, vDSP.sum(kernel))
      var input = pixels
      var output = [Float](repeating: 0, count: pixels.count)
      input.withUnsafeMutableBytes { from in
        output.withUnsafeMutableBytes { to in
          let rowBytes = width * MemoryLayout<Float>.stride
          var source = vImage_Buffer(
            data: from.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width),
            rowBytes: rowBytes)
          var target = vImage_Buffer(
            data: to.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width),
            rowBytes: rowBytes)
          _ = vImageSepConvolve_PlanarF(
            &source, &target, nil, 0, 0, kernel, UInt32(kernel.count), kernel, UInt32(kernel.count), 0, 0,
            vImage_Flags(kvImageEdgeExtend))
        }
      }
      return output
    }
  }
#endif
