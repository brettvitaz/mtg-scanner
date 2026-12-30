#if DEBUG
  import Accelerate

  /// Tells a second picture of the same, unmoved card from a picture of another copy. The two pictures
  /// are lined up on the card, then compared around its edge. That band holds the card's outline, the
  /// station and the cards underneath, which all change when another copy lands on the stack.
  struct OfflineSameScan: Sendable {
    /// Correlation of fine detail on the card and in the band around its edge.
    struct Match: Sendable {
      let card: Double
      let edge: Double

      var isSame: Bool { card >= OfflineSameScan.cardLimit && edge >= OfflineSameScan.edgeLimit }
    }

    static let width = 512
    static let height = 720
    /// Set on 2,410 saved pairs of back-to-back scans; see the plan document. Neatly stacked copies
    /// reach about 0.98, so some repeats are kept rather than ever dropping a real copy.
    static let edgeLimit = 0.99
    static let cardLimit = 0.95

    let gray: [Float]

    init(_ pixels: OfflinePixels) throws {
      gray = try Self.shrink(pixels)
    }

    /// Nil when the pictures can't be lined up, which leaves both scans in place.
    func match(with earlier: OfflineSameScan) -> Match? {
      guard let transform = OfflineAlignment.transform(moving: gray, onto: earlier.gray) else { return nil }
      return Self.compare(earlier.gray, moved(by: transform))
    }

    /// Averages every source pixel into its target, so fine print shrinks the same way in both pictures.
    private static func shrink(_ pixels: OfflinePixels) throws -> [Float] {
      guard pixels.width >= width, pixels.height >= height else { throw OfflineError.invalidImage }
      let columns = shares(from: pixels.width, to: width), rows = shares(from: pixels.height, to: height)
      var sums = [Float](repeating: 0, count: width * height)
      var line = [Float](repeating: 0, count: width)
      pixels.rgba.withUnsafeBufferPointer { rgba in
        for y in 0..<pixels.height {
          for x in 0..<width { line[x] = 0 }
          for x in 0..<pixels.width {
            let start = (y * pixels.width + x) * 4
            let value = 0.299 * Float(rgba[start]) + 0.587 * Float(rgba[start + 1]) + 0.114 * Float(rgba[start + 2])
            let share = columns[x]
            line[share.first] += value * share.part
            if share.part < 1 { line[share.first + 1] += value * (1 - share.part) }
          }
          let share = rows[y]
          for x in 0..<width { sums[share.first * width + x] += line[x] * share.part }
          if share.part < 1 {
            for x in 0..<width { sums[(share.first + 1) * width + x] += line[x] * (1 - share.part) }
          }
        }
      }
      let area = Float(pixels.width * pixels.height) / Float(width * height)
      return vDSP.divide(sums, area)
    }

    /// The first target pixel each source pixel falls on, and how much of it lands there.
    private static func shares(from source: Int, to target: Int) -> [(first: Int, part: Float)] {
      let scale = Double(target) / Double(source)
      return (0..<source).map { index in
        let start = Double(index) * scale, end = start + scale
        let first = min(Int(start), target - 1)
        let inside = min(end, Double(first + 1)) - start
        return (first, first == target - 1 ? 1 : Float(inside / scale))
      }
    }

    private func moved(by transform: [Double]) -> [Float] {
      var moved = [Float](repeating: .nan, count: gray.count)
      for y in 0..<Self.height {
        for x in 0..<Self.width {
          let u = Double(x - Self.width / 2) / 256, v = Double(y - Self.height / 2) / 256
          let depth = transform[6] * u + transform[7] * v + 1
          moved[y * Self.width + x] = sample(
            x: Float((transform[0] * u + transform[1] * v + transform[2]) / depth * 256) + Float(Self.width / 2),
            y: Float((transform[3] * u + transform[4] * v + transform[5]) / depth * 256) + Float(Self.height / 2))
        }
      }
      return moved
    }

    private func sample(x: Float, y: Float) -> Float {
      guard x >= 0, y >= 0, x < Float(Self.width - 1), y < Float(Self.height - 1) else { return .nan }
      let column = Int(x), row = Int(y), right = x - Float(column), down = y - Float(row)
      let start = row * Self.width + column
      let top = gray[start] * (1 - right) + gray[start + 1] * right
      let bottom = gray[start + Self.width] * (1 - right) + gray[start + Self.width + 1] * right
      return top * (1 - down) + bottom * down
    }

    private static func compare(_ first: [Float], _ second: [Float]) -> Match? {
      // Pixels outside the later picture count for neither side.
      let known = second.map { $0.isNaN ? Float(0) : 1 }
      let reach = OfflineAlignment.blur(known, sigma: 3)
      let one = detail(first), two = detail(zip(first, second).map { $1.isNaN ? $0 : $1 })
      var card = Correlation(), edge = Correlation()
      for y in 0..<height {
        for x in 0..<width {
          let index = y * width + x
          guard reach[index] > 0.999 else { continue }
          if y > 60, y < 660, x > 45, x < 467 {
            card.add(one[index], two[index])
          } else if y < 28 || y > 692 || x < 20 || x > 492 {
            edge.add(one[index], two[index])
          }
        }
      }
      guard card.count > 100_000, edge.count > 15_000 else { return nil }
      return Match(card: card.value, edge: edge.value)
    }

    private static func detail(_ pixels: [Float]) -> [Float] {
      vDSP.subtract(OfflineAlignment.blur(pixels, sigma: 1), OfflineAlignment.blur(pixels, sigma: 6))
    }

    private struct Correlation {
      private var sums = (x: 0.0, y: 0.0, xx: 0.0, yy: 0.0, xy: 0.0)
      private(set) var count = 0

      mutating func add(_ first: Float, _ second: Float) {
        let x = Double(first), y = Double(second)
        sums = (sums.x + x, sums.y + y, sums.xx + x * x, sums.yy + y * y, sums.xy + x * y)
        count += 1
      }

      var value: Double {
        let n = Double(count)
        let spread = (sums.xx - sums.x * sums.x / n) * (sums.yy - sums.y * sums.y / n)
        return spread > 0 ? (sums.xy - sums.x * sums.y / n) / spread.squareRoot() : 0
      }
    }
  }

  /// The last scan that was kept. A repeat is only looked for in a scan of the same name.
  struct OfflineLastScan {
    private var name: String?
    private var scan: OfflineSameScan?
    private var frame: OfflineFrame?
    private var id = UUID()

    func match(name: String, scan: OfflineSameScan?) -> OfflineSameScan.Match? {
      guard name == self.name, let earlier = self.scan, let scan else { return nil }
      return scan.match(with: earlier)
    }

    /// Set when the picture shows the last kept card after somebody pushed it into place.
    func replacement(name: String, frame: OfflineFrame) -> OfflineReplacement? {
      guard name == self.name, let reason = self.frame.flatMap({ frame.replacement(of: $0) }) else { return nil }
      return OfflineReplacement(id: id, reason: reason)
    }

    /// Pass no frame for a capture that must never be replaced.
    mutating func keep(name: String, scan: OfflineSameScan?, frame: OfflineFrame?, id: UUID) {
      self.name = name
      self.scan = scan
      self.frame = frame
      self.id = id
    }

    /// Something else landed on the last kept card, so the next picture shows another one.
    mutating func protect() { frame = nil }
  }
#endif
