#if DEBUG
  import CryptoKit
  import Foundation

  struct OfflineIndexConfiguration: Decodable {
    let n: Int
    let d: Int
    let f: Int
    let parentIDs: [String]
    let faceParentIndices: [Int]
    let ids: [String]
    let topK: Int

    enum CodingKeys: String, CodingKey {
      case n, d, f, ids
      case parentIDs = "parent_ids"
      case faceParentIndices = "face_parent_indices"
      case topK = "top_k"
    }
  }

  final class OfflineAssets {
    let root: URL
    let catalog: [OfflineCatalogRow]
    let byID: [String: OfflineCatalogRow]
    let metadata: [String: OfflineMetadata]
    let configuration: OfflineIndexConfiguration
    let base: Data
    let faces: Data

    init(root: URL) throws {
      self.root = root
      try Self.verifyManifest(root)
      catalog = try Self.load([OfflineCatalogRow].self, "catalog.json", root)
      guard Set(catalog.map(\.id)).count == catalog.count else { throw OfflineError.invalidAssets }
      byID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
      metadata = try Self.load([String: OfflineMetadata].self, "metadata.json", root)
      configuration = try Self.load(OfflineIndexConfiguration.self, "config.json", root)
      base = try Data(contentsOf: root.appendingPathComponent("base.f32"), options: .alwaysMapped)
      faces = try Data(contentsOf: root.appendingPathComponent("faces.f32"), options: .alwaysMapped)
      try validateIndex()
    }

    static func load<T: Decodable>(_ type: T.Type, _ name: String, _ root: URL) throws -> T {
      try JSONDecoder().decode(type, from: Data(contentsOf: root.appendingPathComponent(name)))
    }

    private func validateIndex() throws {
      let config = configuration
      guard config.n == 107_122, config.d == 512, config.f == 110, config.topK == 20,
        config.parentIDs.count == 55, config.ids.count == 107_177,
        Set(config.ids).count == config.ids.count,
        Array(config.ids.suffix(55)) == config.parentIDs,
        config.faceParentIndices.count == config.f,
        config.faceParentIndices.allSatisfy({ config.parentIDs.indices.contains($0) }),
        Set(config.faceParentIndices).count == config.parentIDs.count,
        config.ids.allSatisfy({ byID[$0] != nil }),
        base.count == config.n * config.d * 4, faces.count == config.f * config.d * 4
      else { throw OfflineError.invalidAssets }
      for data in [base, faces] {
        guard data.withUnsafeBytes({ $0.bindMemory(to: Float.self).allSatisfy(\.isFinite) }) else {
          throw OfflineError.invalidAssets
        }
      }
    }

    private static func verifyManifest(_ root: URL) throws {
      let url = root.appendingPathComponent("manifest.json")
      guard FileManager.default.fileExists(atPath: url.path) else {
        throw OfflineError.missingAssets
      }
      let entries = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
      let required = Set([
        "catalog.json", "metadata.json", "unicode.json", "config.json", "base.f32", "faces.f32"
      ])
      guard required.isSubset(of: Set(entries.keys)),
        entries.keys.contains(where: { $0.hasPrefix("clip-image-fp32.mlmodelc/") })
      else { throw OfflineError.invalidAssets }
      try verifyInventory(root, entries: entries)
      for (path, expected) in entries {
        guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
          throw OfflineError.invalidAssets
        }
        let bytes = try Data(contentsOf: root.appendingPathComponent(path), options: .alwaysMapped)
        let actual = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard actual == expected else { throw OfflineError.invalidAssets }
      }
    }
    private static func verifyInventory(_ root: URL, entries: [String: String]) throws {
      guard let files = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]
      ) else { throw OfflineError.invalidAssets }
      var actual = Set<String>()
      for case let file as URL in files {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true else { throw OfflineError.invalidAssets }
        if values.isRegularFile == true {
          let relative = String(file.path.dropFirst(root.path.count + 1))
          if relative != "manifest.json" { actual.insert(relative) }
        }
      }
      guard actual == Set(entries.keys) else { throw OfflineError.invalidAssets }
    }

  }
#endif
