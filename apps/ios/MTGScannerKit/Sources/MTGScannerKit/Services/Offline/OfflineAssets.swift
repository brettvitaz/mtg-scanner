import CryptoKit
import Foundation

  /// Which printing each row of the vector matrix belongs to, as positions in the catalog.
  struct OfflineIndex: Decodable {
    let dimensions: Int
    let vectorOwners: [Int]

    enum CodingKeys: String, CodingKey {
      case dimensions
      case vectorOwners = "vector_owners"
    }
  }

  final class OfflineAssets {
    let root: URL
    let catalog: [OfflineCatalogRow]
    let index: OfflineIndex
    let vectors: Data

    init(root: URL) throws {
      self.root = root
      try Self.verifyManifest(root)
      catalog = try Self.load([OfflineCatalogRow].self, "catalog.json", root)
      index = try Self.load(OfflineIndex.self, "index.json", root)
      vectors = try Data(contentsOf: root.appendingPathComponent("vectors.f32"), options: .alwaysMapped)
      try validateIndex()
    }

    static func load<T: Decodable>(_ type: T.Type, _ name: String, _ root: URL) throws -> T {
      try JSONDecoder().decode(type, from: Data(contentsOf: root.appendingPathComponent(name)))
    }

    private func validateIndex() throws {
      guard index.dimensions == 512, Set(catalog.map(\.id)).count == catalog.count,
        Set(index.vectorOwners) == Set(catalog.indices),
        vectors.count == index.vectorOwners.count * index.dimensions * MemoryLayout<Float>.size
      else { throw OfflineError.invalidAssets }
    }

    private static func verifyManifest(_ root: URL) throws {
      let url = root.appendingPathComponent("manifest.json")
      guard FileManager.default.fileExists(atPath: url.path) else {
        throw OfflineError.missingAssets
      }
      let entries = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
      let required = Set([
        "catalog.json", "index.json", "vectors.f32", "unicode.json", "list-mark.json",
        OfflineCardDetails.Table.fileName, FoilTreatments.fileName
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
