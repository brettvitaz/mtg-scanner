#if DEBUG
  import Foundation

  final class OfflineRouting {
    let validSets: Set<String>
    private let normalizer: OfflineNormalizer
    private let catalog: [OfflineCatalogRow]
    private let metadata: [String: OfflineMetadata]
    private var aliases = [String: Set<String>]()

    convenience init(assets: OfflineAssets) throws {
      let normalizer = try OfflineNormalizer(url: assets.root.appendingPathComponent("unicode.json"))
      self.init(catalog: assets.catalog, metadata: assets.metadata, normalizer: normalizer)
    }

    init(catalog: [OfflineCatalogRow], metadata: [String: OfflineMetadata], normalizer: OfflineNormalizer) {
      self.normalizer = normalizer
      self.catalog = catalog
      self.metadata = metadata
      validSets = Set(catalog.map(\.set))
      for row in catalog {
        for alias in Set([row.name] + row.name.components(separatedBy: " // ")) {
          let key = normalizer.normalize(alias)
          if !key.isEmpty { aliases[key, default: []].insert(row.name) }
        }
      }
    }

    func title(_ lines: [OfflineTextLine]) throws -> String? {
      var matches = Set<String>()
      for line in lines {
        let bounds = try clipped(line)
        let key = normalizer.normalize(line.text)
        if bounds[1] >= 0.72 && bounds[2] >= 0.15 && line.confidence >= 0.5 && !key.isEmpty {
          matches.formUnion(aliases[key] ?? [])
        }
      }
      return matches.count == 1 ? matches.first : nil
    }

    private func clipped(_ line: OfflineTextLine) throws -> [Double] {
      let values = [line.x, line.y, line.width, line.height, line.confidence]
      guard values.allSatisfy(\.isFinite), (0...1).contains(line.confidence) else {
        throw OfflineError.invalidImage
      }
      let left = max(0, line.x)
      let bottom = max(0, line.y)
      let right = min(1, line.x + line.width)
      let upper = min(1, line.y + line.height)
      let bounds = [left, bottom, right - left, upper - bottom].map {
        $0 >= -1e-6 && $0 <= 1 + 1e-6 ? min(1, max(0, $0)) : $0
      }
      guard bounds.allSatisfy({ (0...1).contains($0) }), bounds[2] > 0, bounds[3] > 0 else {
        throw OfflineError.invalidImage
      }
      return bounds
    }

    func choose(name: String?, pair: [String]?, search: OfflineSearchResult) throws
      -> OfflineCatalogRow {
      guard let baseline = search.top.first else { throw OfflineError.noCandidates }
      var candidates = [OfflineCatalogRow]()
      if let name, let pair {
        candidates = catalog.filter { $0.matches(name: name) && printedTuple($0) == pair }
      } else if let name {
        candidates = search.top.filter { $0.matches(name: name) }
      } else if let pair {
        let proposals = catalog.filter {
          $0.matches(name: baseline.name) && printedTuple($0) == pair
        }
        let ids = [baseline.id] + proposals.map(\.id)
        if proposals.count == 1 && ids.allSatisfy({ metadata[$0]?.risky == false }) {
          candidates = proposals
        }
      }
      // Every result is an unconfirmed review candidate, never a physical variant assertion.
      return candidates.sorted {
        let left = search.scores[$0.id] ?? -.infinity
        let right = search.scores[$1.id] ?? -.infinity
        return left == right ? $0.id < $1.id : left > right
      }.first ?? baseline
    }

    private func printedTuple(_ row: OfflineCatalogRow) -> [String] {
      var set = row.set
      var number = row.collectorNumber
      if normalizer.fold(set) == "plst", let separator = number.lastIndex(of: "-") {
        set = String(number[..<separator])
        number = String(number[number.index(after: separator)...])
      }
      number = String(normalizer.fold(number).drop(while: { $0 == "0" }))
      return [normalizer.fold(set), number.isEmpty ? "0" : number]
    }
  }
#endif
