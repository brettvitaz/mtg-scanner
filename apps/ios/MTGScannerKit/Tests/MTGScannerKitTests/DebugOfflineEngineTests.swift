#if DEBUG
  import CryptoKit
  import XCTest
  @testable import MTGScannerKit

  final class DebugOfflineEngineTests: XCTestCase {
    func testFooterAcceptsSpacedSetAndPromoRarity() {
      let lines = [
        OfflineTextLine(text: "D O M EN", confidence: 1, x: 0.1, y: 0.02, width: 0.3, height: 0.03),
        OfflineTextLine(text: "280 P", confidence: 1, x: 0.1, y: 0.06, width: 0.2, height: 0.03)
      ]
      XCTAssertEqual(OfflineFooter.parse(lines, validSets: ["dom"]), ["dom", "280"])
    }

    func testFooterRejectsConflictingCollectorNumbers() {
      let lines = ["DOM EN", "280 P", "281 R"].map {
        OfflineTextLine(text: $0, confidence: 1, x: 0.1, y: 0.02, width: 0.3, height: 0.03)
      }
      XCTAssertNil(OfflineFooter.parse(lines, validSets: ["dom"]))
    }

    func testResultNeverConfirmsFinishOrUsesSimilarityAsConfidence() {
      let row = OfflineCatalogRow(id: "example", name: "Card", set: "abc", collectorNumber: "7")
      let result = row.recognizedCard()
      XCTAssertEqual(result.title, "Card")
      XCTAssertEqual(result.scryfallId, "example")
      XCTAssertEqual(result.confidence, 0)
      XCTAssertNil(result.foil)
      XCTAssertNil(result.imageUrl)
      XCTAssertNil(result.setSymbolUrl)
    }

    func testMissingAssetsFailClosed() throws {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      XCTAssertThrowsError(try OfflineAssets(root: directory))
    }
    func testResizePreservesSolidRGBAndChannelNormalization() {
      let pixels = OfflinePixels(rgba: [255, 0, 128, 255], width: 1, height: 1)
      let tensor = pixels.tensor()
      XCTAssertEqual(tensor.count, 150_528)
      XCTAssertEqual(tensor[0], (1 - Float(0.48145466)) / Float(0.26862954), accuracy: 1e-6)
      XCTAssertEqual(tensor[50_176], -Float(0.4578275) / Float(0.26130258), accuracy: 1e-6)
      XCTAssertEqual(tensor[100_352], (Float(128) / 255 - Float(0.40821073)) / Float(0.27577711), accuracy: 1e-6)
    }

    func testRetrievalTieOrderingUsesOriginalRowIndex() {
      XCTAssertEqual(OfflineRetrieval.best([0.2, 0.8, 0.8, 0.1], count: 3), [1, 2, 0])
    }

    func testRiskyFooterOnlyPreservesBaselineButExactTitleCanSelectCandidate() throws {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let url = directory.appendingPathComponent("unicode.json")
      try Data(#"{"mapping":{},"casefold":{},"identity_ranges":[[97,122]]}"#.utf8).write(to: url)
      let normalizer = try OfflineNormalizer(url: url)
      let baseline = OfflineCatalogRow(id: "base", name: "card", set: "abc", collectorNumber: "1")
      let promo = OfflineCatalogRow(id: "promo", name: "card", set: "abc", collectorNumber: "2")
      let metadata = [
        "base": OfflineMetadata(promo: false, set: "abc", setType: "expansion", games: ["paper"]),
        "promo": OfflineMetadata(promo: true, set: "abc", setType: "promo", games: ["paper"])
      ]
      let routing = OfflineRouting(catalog: [baseline, promo], metadata: metadata, normalizer: normalizer)
      let search = OfflineSearchResult(top: [baseline], scores: ["base": 0.9, "promo": 0.8])
      XCTAssertEqual(try routing.choose(name: nil, pair: ["abc", "2"], search: search).id, "base")
      XCTAssertEqual(try routing.choose(name: "card", pair: ["abc", "2"], search: search).id, "promo")
    }

    func testBicubicResizeMatchesSyntheticPillowOracle() {
      // Pillow RGB bicubic, 3x5 deterministic chart resized to 7x9. No captured image fixture.
      let rgb = (0..<45).map { UInt8(($0 * 37 + 19) % 256) }
      let rgba = stride(from: 0, to: rgb.count, by: 3).flatMap { index -> [UInt8] in
        [rgb[index], rgb[index + 1], rgb[index + 2], 255]
      }
      let pixels = OfflinePixels(rgba: rgba, width: 3, height: 5)
      let resized = OfflineResize.resize(pixels, width: 7, height: 9)
      let hash = SHA256.hash(data: Data(resized)).map { String(format: "%02x", $0) }.joined()
      XCTAssertEqual(hash, "7a966686dac15f9e2d542fdb5243d803bf2a2c33f401e2f919491a82089d5e4a")
    }

    func testCropRejectsInvalidGeometry() {
      let pixels = OfflinePixels(rgba: [0, 0, 0, 255], width: 1, height: 1)
      XCTAssertThrowsError(try pixels.crop([]))
      XCTAssertThrowsError(try pixels.crop([0, 0, 2, 1]))
    }

    func testOversizedOptionalROIIsSkippedWithoutDroppingImageGuess() throws {
      // No allocation or decode: the resource guard runs before pixel access.
      let pixels = OfflinePixels(rgba: [], width: 2_200, height: 3_000)
      XCTAssertNil(try pixels.optionalOCRCrop([0.04, 0.025, 0.78, 0.16]))
      XCTAssertThrowsError(try pixels.optionalOCRCrop([]))
    }

  }
#endif
