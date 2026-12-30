#if DEBUG
  import Foundation

  /// Finds catalog names that resemble a line of recognized text, allowing a few wrong letters.
  final class OfflineTitleIndex {
    private let normalizer: OfflineNormalizer
    private var names = [String: Set<String>]()
    private let keys: [String]
    private let letters: [[UInt32]]
    private var keysByTrigram = [UInt64: [Int32]]()

    init(names catalogNames: [String: [String]], normalizer: OfflineNormalizer) {
      self.normalizer = normalizer
      for (name, aliases) in catalogNames {
        for alias in aliases {
          let key = normalizer.normalize(alias)
          if !key.isEmpty { names[key, default: []].insert(name) }
        }
      }
      keys = names.keys.filter { $0.unicodeScalars.count > 1 }.sorted()
      letters = keys.map { $0.unicodeScalars.map(\.value) }
      for (index, key) in letters.enumerated() {
        for trigram in Self.trigrams(key) { keysByTrigram[trigram, default: []].append(Int32(index)) }
      }
    }

    /// Similarity from 0 to 1 for each plausible catalog name.
    func matches(_ line: String) -> [String: Double] {
      let text = normalizer.normalize(line)
      let letters = text.unicodeScalars.map(\.value)
      guard letters.count >= 3 else { return [:] }
      if let exact = names[text] { return Dictionary(uniqueKeysWithValues: exact.map { ($0, 1) }) }
      let shortened = matchesWithoutTrailingWords(text)
      return letters.count < 5
        ? shortened : similarNames(letters).merging(shortened, uniquingKeysWith: max)
    }

    /// Names spelled exactly as in the line, ignoring very short ones that turn up by accident.
    func exactNames(_ line: String) -> Set<String> {
      let text = normalizer.normalize(line)
      return text.unicodeScalars.count >= 4 ? names[text] ?? [] : []
    }

    /// Mana symbols are often read as one or two extra words after the name.
    private func matchesWithoutTrailingWords(_ text: String) -> [String: Double] {
      let words = text.split(separator: " ")
      for dropped in 1...2 where dropped < words.count {
        let query = words.dropLast(dropped).joined(separator: " ")
        guard query.unicodeScalars.count >= 6 else { return [:] }
        if let exact = names[query] {
          return Dictionary(uniqueKeysWithValues: exact.map { ($0, 1 - 0.03 * Double(dropped)) })
        }
      }
      return [:]
    }

    private func similarNames(_ query: [UInt32]) -> [String: Double] {
      var shared = [Int32: Int]()
      for trigram in Self.trigrams(query) {
        for key in keysByTrigram[trigram] ?? [] { shared[key, default: 0] += 1 }
      }
      let closest = shared.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(25)
      var result = [String: Double]()
      for (index, _) in closest {
        let key = letters[Int(index)]
        let longest = max(query.count, key.count)
        let limit = max(1, longest / 4)
        guard let distance = Self.distance(query, key, limit: limit) else { continue }
        for name in names[keys[Int(index)]] ?? [] {
          result[name] = max(result[name] ?? 0, 1 - Double(distance) / Double(longest))
        }
      }
      return result
    }

    private static func trigrams(_ letters: [UInt32]) -> Set<UInt64> {
      Set((0..<max(1, letters.count - 2)).map { start in
        letters[start..<min(start + 3, letters.count)].reduce(UInt64(1)) { $0 << 21 | UInt64($1) }
      })
    }

    /// Edit distance, or nil when it exceeds the limit.
    static func distance(_ left: [UInt32], _ right: [UInt32], limit: Int) -> Int? {
      guard abs(left.count - right.count) <= limit else { return nil }
      var previous = Array(0...right.count)
      for (row, letter) in left.enumerated() {
        var current = [row + 1]
        current.reserveCapacity(right.count + 1)
        for (column, other) in right.enumerated() {
          let replaced = previous[column] + (letter == other ? 0 : 1)
          current.append(min(previous[column + 1] + 1, current[column] + 1, replaced))
        }
        guard (current.min() ?? 0) <= limit else { return nil }
        previous = current
      }
      return previous.last.flatMap { $0 <= limit ? $0 : nil }
    }
  }
#endif
