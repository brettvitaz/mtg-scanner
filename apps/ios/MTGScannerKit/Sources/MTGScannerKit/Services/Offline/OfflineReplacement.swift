#if DEBUG
  import Foundation

  /// A recognized card for the queue, which may take the place of an earlier capture.
  struct OfflineScan: Sendable {
    let card: RecognizedCard
    var id = UUID()
    /// The earlier capture this picture is a better picture of.
    var replaces: UUID?
  }

  struct OfflineReplacement: Sendable, Equatable {
    let id: UUID
    let reason: Reason

    /// What was wrong with the earlier picture.
    enum Reason: String, Encodable, Sendable { case tilted, hand }
  }

  /// Tells whether a picture shows the same card as the last one after somebody pushed it into place.
  /// A second copy can't lie flat over a tilted card, and it shows the same art, so neither the size
  /// nor a missing finger can come from another copy lying where the first one did.
  struct OfflineFrame: Sendable {
    /// Two copies lying flat differ by a few percent, a tilted card by a quarter or more.
    static let tiltedSize = 1.15
    /// Share of the picture. On cards lying flat, fingers measured 0.05 and up, other changes under 0.01.
    static let handShare = 0.02

    private static let width = 96
    private static let height = 134
    private static let reach = 6

    private struct Color {
      let light, red, blue: Float

      var isSkin: Bool { (138...175).contains(red) && (85...125).contains(blue) && light > 25 }

      func distance(to other: Color, brightness: Float) -> Float {
        let red = red - other.red, blue = blue - other.blue
        return (red * red + blue * blue).squareRoot() + abs(light - brightness * other.light) / 2
      }
    }

    private let size: Double
    private let colors: [Color]

    init(_ pixels: OfflinePixels) {
      size = Double(pixels.width * pixels.height).squareRoot()
      let rgb = OfflineResize.resize(pixels, width: Self.width, height: Self.height)
      colors = stride(from: 0, to: rgb.count, by: 3).map { index in
        let red = Float(rgb[index]), blue = Float(rgb[index + 2])
        let light = 0.299 * red + 0.587 * Float(rgb[index + 1]) + 0.114 * blue
        return Color(light: light, red: (red - light) * 0.713 + 128, blue: (blue - light) * 0.564 + 128)
      }
    }

    /// Nil when the earlier picture was fine, so this one shows another copy.
    func replacement(of earlier: OfflineFrame) -> OfflineReplacement.Reason? {
      let ratio = earlier.size / size
      if ratio >= Self.tiltedSize { return .tilted }
      guard ratio > 1 / Self.tiltedSize, handShare(in: earlier) >= Self.handShare else { return nil }
      return .hand
    }

    /// The largest skin-colored area of the earlier picture that is gone in this one.
    func handShare(in earlier: OfflineFrame) -> Double {
      guard earlier.colors.contains(where: \.isSkin), hasSameWhiteBalance(as: earlier) else { return 0 }
      let brightness = earlier.brightness / max(brightness, 1)
      let gone = earlier.colors.indices.map { index in
        earlier.colors[index].isSkin && !isNear(earlier.colors[index], at: index, brightness: brightness)
      }
      return Double(Self.largestArea(of: gone)) / Double(gone.count)
    }

    private var brightness: Float { colors.reduce(0) { $0 + $1.light } / Float(colors.count) }

    private func hasSameWhiteBalance(as earlier: OfflineFrame) -> Bool {
      let middle = { (part: (Color) -> Float) in
        zip(self.colors, earlier.colors).map { part($0) - part($1) }.sorted()[self.colors.count / 2]
      }
      return abs(middle(\.red)) < 6 && abs(middle(\.blue)) < 6
    }

    /// The card may lie a little to the side, so look around the same spot.
    private func isNear(_ color: Color, at index: Int, brightness: Float) -> Bool {
      let x = index % Self.width, y = index / Self.width
      for row in stride(from: y - Self.reach, through: y + Self.reach, by: 2) {
        for column in stride(from: x - Self.reach, through: x + Self.reach, by: 2) {
          let near = min(max(row, 0), Self.height - 1) * Self.width + min(max(column, 0), Self.width - 1)
          if color.distance(to: colors[near], brightness: brightness) <= 14 { return true }
        }
      }
      return false
    }

    /// Counts pixels whose neighbors are all set too, so thin outlines never join up.
    private static func largestArea(of mask: [Bool]) -> Int {
      var open = mask.indices.map { index in
        let x = index % width, y = index / width
        guard x > 0, y > 0, x < width - 1, y < height - 1 else { return false }
        return (-1...1).allSatisfy { row in (-1...1).allSatisfy { mask[index + row * width + $0] } }
      }
      var largest = 0
      for start in open.indices where open[start] {
        open[start] = false
        var area = [start], next = 0
        while next < area.count {
          // The outermost pixels are never set, so every neighbor is inside the picture.
          for near in [area[next] - 1, area[next] + 1, area[next] - width, area[next] + width] where open[near] {
            open[near] = false
            area.append(near)
          }
          next += 1
        }
        largest = max(largest, area.count)
      }
      return largest
    }
  }
#endif
