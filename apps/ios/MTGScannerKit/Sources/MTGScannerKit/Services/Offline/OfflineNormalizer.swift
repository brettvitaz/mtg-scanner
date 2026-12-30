#if DEBUG
  import Foundation

  final class OfflineNormalizer {
    private struct Table: Decodable {
      let mapping: [String: String]
      let casefold: [String: String]
      let identityRanges: [[UInt32]]
      enum CodingKeys: String, CodingKey {
        case mapping, casefold
        case identityRanges = "identity_ranges"
      }
    }

    private let mapping: [UInt32: String]
    private let folding: [UInt32: String]
    private let ranges: [[UInt32]]

    init(url: URL) throws {
      let table = try JSONDecoder().decode(Table.self, from: Data(contentsOf: url))
      mapping = try Self.convert(table.mapping)
      folding = try Self.convert(table.casefold)
      guard table.identityRanges.allSatisfy({ $0.count == 2 && $0[0] <= $0[1] }) else {
        throw OfflineError.invalidAssets
      }
      ranges = table.identityRanges
    }

    private static func convert(_ raw: [String: String]) throws -> [UInt32: String] {
      var result = [UInt32: String]()
      for (key, value) in raw {
        guard let scalar = UInt32(key), result[scalar] == nil else {
          throw OfflineError.invalidAssets
        }
        result[scalar] = value
      }
      return result
    }

    func fold(_ text: String) -> String {
      text.unicodeScalars.map { folding[$0.value] ?? String($0) }.joined()
    }

    func normalize(_ text: String) -> String {
      var result = ""
      for scalar in text.unicodeScalars {
        if let value = mapping[scalar.value] {
          result += value
        } else if allowed(scalar.value) {
          result.unicodeScalars.append(scalar)
        }
      }
      return result.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    private func allowed(_ value: UInt32) -> Bool {
      var left = 0
      var right = ranges.count
      while left < right {
        let middle = (left + right) / 2
        if ranges[middle][1] < value { left = middle + 1 } else { right = middle }
      }
      return left < ranges.count && ranges[left][0] <= value
    }
  }
#endif
