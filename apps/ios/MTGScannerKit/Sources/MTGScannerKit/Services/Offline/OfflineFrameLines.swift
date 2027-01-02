import CoreGraphics
import Foundation
import ImageIO

  /// The lines of a card frame, as the places where its average picture changes most, and how brightness changes there.
  struct OfflineFrameLines {
    static let size = (width: 244, height: 340)

    /// How far a picture is moved, stretched, turned and skewed to lie on the card.
    struct Place {
      var values: [Double] = Array(repeating: 0, count: 8)

      func moved(x: Double, y: Double) -> (x: Double, y: Double) {
        let u = x / Double(size.width) - 0.5, v = y / Double(size.height) - 0.5
        return (
          x + values[0] + values[1] * u + values[2] * v + values[6] * u * v,
          y + values[3] + values[4] * v + values[5] * u + values[7] * u * v
        )
      }
    }

    /// How brightness changes to the right and downward.
    struct Slopes {
      let right: [Float]
      let down: [Float]

      init(_ image: OfflineGrayImage, sigma: Float) {
        let values = image.blurred(sigma: sigma), width = image.width, height = image.height
        var right = [Float](repeating: 0, count: values.count), down = right
        for y in 1..<height - 1 {
          for x in 1..<width - 1 {
            let index = y * width + x
            right[index] = (values[index + 1] - values[index - 1]) / 2
            down[index] = (values[index + width] - values[index - width]) / 2
          }
        }
        self.right = right
        self.down = down
      }
    }

    private struct Point {
      let x, y, right, down: Double
    }
    private let points: [Point]

    /// `share` is the part of the picture that counts as lines. Every `step`th of these points is used.
    init(_ images: [OfflineGrayImage], sigma: Float, share: Double, step: Int) {
      let width = Self.size.width, height = Self.size.height
      let slopes = images.map { Slopes($0, sigma: sigma) }
      var all = [Point]()
      for y in 5..<height - 5 {
        for x in 5..<width - 5 {
          let index = y * width + x
          all.append(Point(
            x: Double(x), y: Double(y), right: slopes.reduce(0) { $0 + Double($1.right[index]) },
            down: slopes.reduce(0) { $0 + Double($1.down[index]) }))
        }
      }
      let strengths = all.map { hypot($0.right, $0.down) }
      let least = strengths.sorted()[Int(Double(all.count) * (1 - share))]
      let chosen = zip(all, strengths).filter { $0.1 > least }
      let middle = chosen.map(\.1).sorted()[chosen.count / 2]
      // No line counts for more than the middle one, so a few strong lines don't decide alone.
      let even = chosen.map { point, strength -> Point in
        let factor = min(1, middle / strength)
        return Point(x: point.x, y: point.y, right: point.right * factor, down: point.down * factor)
      }
      let used = stride(from: 0, to: even.count, by: step).map { even[$0] }
      let length = used.reduce(0) { $0 + $1.right * $1.right + $1.down * $1.down }.squareRoot()
      points = used.map { Point(x: $0.x, y: $0.y, right: $0.right / length, down: $0.down / length) }
    }

    /// The best of a few rough places.
    func start(on slopes: Slopes) -> Place {
      var best = (score: -Double.infinity, place: Place())
      for x in [-7.0, 0, 7] {
        for width in [-12.0, 0, 12] {
          for y in [-9.0, 0, 9] {
            for height in [-16.0, 0, 16] {
              let place = Place(values: [x, width, 0, y, height, 0, 0, 0])
              let score = score(slopes, at: place)
              if score > best.score { best = (score, place) }
            }
          }
        }
      }
      return best.place
    }

    /// Improves the place in ever smaller steps.
    func fit(_ slopes: Slopes, from start: Place) -> (score: Double, place: Place) {
      var best = (score: score(slopes, at: start), place: start)
      var step = 4.0
      while step > 0.1 {
        var hasMoved = false
        for index in 0..<8 {
          for change in [step, -step] {
            var place = best.place
            place.values[index] += change
            let score = score(slopes, at: place)
            guard score > best.score else { continue }
            best = (score, place)
            hasMoved = true
            break
          }
        }
        if !hasMoved { step /= 2 }
      }
      return best
    }

    /// 1 when brightness changes everywhere as in the picture.
    private func score(_ slopes: Slopes, at place: Place) -> Double {
      let width = Self.size.width, height = Self.size.height
      var sum = 0.0, squares = 0.0
      slopes.right.withUnsafeBufferPointer { right in
        slopes.down.withUnsafeBufferPointer { down in
          place.values.withUnsafeBufferPointer { move in
            for point in points {
              let u = point.x / Double(width) - 0.5, v = point.y / Double(height) - 0.5
              let across = point.x + move[0] + move[1] * u + move[2] * v + move[6] * u * v
              let along = point.y + move[3] + move[4] * v + move[5] * u + move[7] * u * v
              let x = min(max(across, 0), Double(width) - 1.001), y = min(max(along, 0), Double(height) - 1.001)
              let index = Int(y) * width + Int(x), a = x - Double(Int(x)), b = y - Double(Int(y))
              let p = (1 - a) * (1 - b), q = a * (1 - b), r = (1 - a) * b, s = a * b
              var toRight = Double(right[index]) * p + Double(right[index + 1]) * q
              toRight += Double(right[index + width]) * r + Double(right[index + width + 1]) * s
              var downward = Double(down[index]) * p + Double(down[index + 1]) * q
              downward += Double(down[index + width]) * r + Double(down[index + width + 1]) * s
              // Glare and print are much stronger than the lines.
              let strength = (toRight * toRight + downward * downward).squareRoot()
              let factor = strength > 6 ? 6 / strength : 1
              sum += factor * (toRight * point.right + downward * point.down)
              squares += factor * factor * strength * strength
            }
          }
        }
      }
      return sum / (squares.squareRoot() + 1e-6)
    }
  }

  extension OfflineGrayImage {
    init?(jpeg: Data) {
      guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
      else { return nil }
      var bytes = [UInt8](repeating: 0, count: image.width * image.height)
      let isDrawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
        guard let context = CGContext(
          data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
          bytesPerRow: image.width, space: image.colorSpace ?? CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return true
      }
      guard isDrawn else { return nil }
      self.init(values: bytes.map(Float.init), width: image.width, height: image.height)
    }

    /// Equal ratios of brightness become equal steps, so dim light changes lines less.
    func logarithmic() -> OfflineGrayImage {
      OfflineGrayImage(values: values.map { 60 * log($0 + 20) }, width: width, height: height)
    }

    /// The brightness between four pixels.
    func value(at point: (x: Double, y: Double)) -> Float {
      let x = Float(min(max(point.x, 0), Double(width) - 1.001))
      let y = Float(min(max(point.y, 0), Double(height) - 1.001))
      let index = Int(y) * width + Int(x), a = x - Float(Int(x)), b = y - Float(Int(y))
      let above = values[index] * (1 - a) + values[index + 1] * a
      let below = values[index + width] * (1 - a) + values[index + width + 1] * a
      return above * (1 - b) + below * b
    }

    func blurred(sigma: Float) -> [Float] {
      let radius = Int(3 * sigma + 1)
      let weights = (-radius...radius).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
      let total = weights.reduce(0, +)
      var across = [Float](repeating: 0, count: values.count), output = across
      for y in 0..<height {
        for x in 0..<width {
          var sum: Float = 0
          for offset in -radius...radius {
            sum += weights[offset + radius] * values[y * width + min(max(x + offset, 0), width - 1)]
          }
          across[y * width + x] = sum / total
        }
      }
      for y in 0..<height {
        for offset in -radius...radius {
          let weight = weights[offset + radius] / total, from = min(max(y + offset, 0), height - 1) * width
          for x in 0..<width { output[y * width + x] += weight * across[from + x] }
        }
      }
      return output
    }
  }
