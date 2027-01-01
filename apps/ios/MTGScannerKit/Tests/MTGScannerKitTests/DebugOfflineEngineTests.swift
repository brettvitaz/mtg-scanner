#if DEBUG
  import CryptoKit
  import XCTest
  @testable import MTGScannerKit

  final class DebugOfflineEngineTests: XCTestCase {
    func testResultLeavesAnUnknownFinishAndConfidenceUnclaimed() {
      let row = OfflineCatalogRow(
        id: "example", name: "Card", set: "abc", collectorNumber: "7", artist: "", year: 2020,
        promo: false, odd: false, foil: nil)
      let result = row.recognizedCard(confident: true, foil: nil, details: nil)
      XCTAssertEqual(result.title, "Card")
      XCTAssertEqual(result.scryfallId, "example")
      XCTAssertNil(result.foil)
      XCTAssertNotEqual(result.notes, row.recognizedCard(confident: false, foil: nil, details: nil).notes)
    }

    func testKnownFinishReachesTheResultAndIsNotFlaggedForReview() {
      let row = OfflineCatalogRow(
        id: "example", name: "Card", set: "abc", collectorNumber: "7", artist: "", year: 2020,
        promo: false, odd: false, foil: nil)
      let foil = row.recognizedCard(confident: true, foil: true, details: nil)
      XCTAssertEqual(foil.foil, true)
      XCTAssertEqual(foil.notes, "Local match.")
      XCTAssertEqual(row.recognizedCard(confident: true, foil: false, details: nil).foil, false)
    }

    func testAutomaticCapturesDropWhatCannotBeANewCard() throws {
      let same = OfflineSameScan.Match(card: 0.99, edge: 0.995)
      XCTAssertThrowsError(try result(.covered).card(automatic: true)) { XCTAssertTrue(OfflineError.isDrop($0)) }
      XCTAssertThrowsError(try result(.nothing).card(automatic: true)) { XCTAssertTrue(OfflineError.isDrop($0)) }
      XCTAssertThrowsError(try result(.match, same).card(automatic: true)) { XCTAssertTrue(OfflineError.isDrop($0)) }
      XCTAssertEqual(try result(.match).card(automatic: true).title, "Storm Crow")
      XCTAssertFalse(OfflineError.isDrop(OfflineError.missingAssets))
    }

    func testManualCapturesKeepEveryPicture() throws {
      let same = OfflineSameScan.Match(card: 0.99, edge: 0.995)
      XCTAssertEqual(try result(.covered).card(automatic: false).title, "Storm Crow")
      XCTAssertEqual(try result(.match, same).card(automatic: false).title, "Storm Crow")
      let nothing = try result(.nothing).card(automatic: false)
      XCTAssertNil(nothing.title)
      XCTAssertNil(nothing.scryfallId)
    }

    func testACardMissingFromTheDataKeepsItsNameButClaimsNoPrinting() throws {
      let card = try result(.unlisted).card(automatic: true)
      XCTAssertEqual(card.title, "Storm Crow")
      XCTAssertNil(card.scryfallId)
      XCTAssertNil(card.setCode)
      XCTAssertNil(card.collectorNumber)
      XCTAssertEqual(card.notes, "Not in the card data. Check the card.")
      XCTAssertTrue(CollectionItem(from: card).isNameUncertain)
    }

    func testAnUnreadableNameIsToldApartFromAnUnsurePrinting() throws {
      XCTAssertFalse(try result(.match).card(automatic: true).isNameUncertain)
      XCTAssertTrue(try result(.match, isNameSure: false).card(automatic: true).isNameUncertain)
    }

    func testASavedCardRemembersThatItsFoilWasAssumed() throws {
      for isAssumed in [true, false] {
        let card = try result(.match, foil: true, isFoilAssumed: isAssumed).card(automatic: true)
        XCTAssertEqual(card.foil, true)
        XCTAssertEqual(CollectionItem(from: card).isFoilAssumed, isAssumed)
      }
    }

    func testStationDropsACardNamedOnlyByItsRulesText() throws {
      let held = result(.unlisted, nameScore: 0)
      XCTAssertFalse(held.isKept(automatic: true), "A card held in a hand shows its rules text too")
      XCTAssertThrowsError(try held.card(automatic: true))
      XCTAssertTrue(held.isKept(automatic: false))
      XCTAssertEqual(try held.card(automatic: false).title, held.choice.row.name)
      XCTAssertTrue(result(.unlisted).isKept(automatic: true), "A readable title still counts")
    }

    private func result(
      _ verdict: OfflineVerdict, _ match: OfflineSameScan.Match? = nil, nameScore: Double = 1,
      isNameSure: Bool = true, foil: Bool? = nil, isFoilAssumed: Bool = false
    ) -> OfflineRecognition {
      let row = OfflineCatalogRow(
        id: "example", name: "Storm Crow", set: "abc", collectorNumber: "7", artist: "", year: 2020,
        promo: false, odd: false, foil: nil)
      let choice = OfflineChoice(
        row: row, confident: false, nameScore: nameScore, nameMargin: 3, printingMargin: 0, listMark: nil, foil: foil,
        verdict: verdict, isNameSure: isNameSure, isFoilAssumed: isFoilAssumed)
      return OfflineRecognition(choice: choice, text: OfflineText(), seconds: [:], repeatMatch: match, details: nil)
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

    func testListMarkIsFoundOnlyWhereItIsPrinted() throws {
      let template = OfflineListMark.Template(
        width: 31, height: 42, pixels: (0..<(31 * 42)).map { ($0 % 31 + $0 / 31) % 9 < 4 ? 230 : 20 })
      let detector = try OfflineListMark(template: template)
      XCTAssertGreaterThan(try XCTUnwrap(detector.score(card(with: template))), 0.95)
      XCTAssertLessThan(try XCTUnwrap(detector.score(card(with: nil))), OfflineListMark.threshold)
      XCTAssertNil(try detector.score(OfflinePixels(rgba: [], width: 1020, height: 732)))
    }

    private func card(with mark: OfflineListMark.Template?) -> OfflinePixels {
      var rgba = [UInt8](repeating: 20, count: 732 * 1020 * 4)
      for index in mark?.pixels.indices ?? 0..<0 {
        guard let mark else { continue }
        let start = ((930 + index / mark.width) * 732 + 14 + index % mark.width) * 4
        for channel in 0..<3 { rgba[start + channel] = mark.pixels[index] }
      }
      return OfflinePixels(rgba: rgba, width: 732, height: 1020)
    }

    func testRunLogKeepsHowLongAPhotoTook() throws {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      let log = OfflineRunLog(directory: directory)

      log.recordPhoto(cards: 9, size: CGSize(width: 2376, height: 4224), seconds: 2.5)

      let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      XCTAssertEqual(files.count, 1)
      let entry = try JSONSerialization.jsonObject(
        with: Data(contentsOf: XCTUnwrap(files.first))) as? [String: Any]
      XCTAssertEqual(entry?["cards"] as? Int, 9)
      XCTAssertEqual(entry?["seconds"] as? Double, 2.5)
      XCTAssertEqual(log.unsureScans(), [:])
    }

    func testRunLogKeepsHowAPhotoWasTaken() throws {
      let photo = NSMutableData()
      let picture = try XCTUnwrap(
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }.cgImage)
      let file = try XCTUnwrap(CGImageDestinationCreateWithData(photo, "public.jpeg" as CFString, 1, nil))
      let exif: [CFString: Any] = [
        kCGImagePropertyExifLensModel: "back camera 2.22mm f/2.2", kCGImagePropertyExifFocalLenIn35mmFilm: 28,
        kCGImagePropertyExifISOSpeedRatings: [1000], kCGImagePropertyExifExposureTime: 0.025
      ]
      CGImageDestinationAddImage(file, picture, [kCGImagePropertyExifDictionary: exif] as CFDictionary)
      XCTAssertTrue(CGImageDestinationFinalize(file))

      let settings = try XCTUnwrap(PhotoCameraSettings(photo: photo as Data))

      XCTAssertEqual(settings.lens, "back camera 2.22mm f/2.2")
      XCTAssertEqual(settings.focalLengthIn35mm, 28)
      XCTAssertEqual(settings.iso, 1000)
      XCTAssertEqual(try XCTUnwrap(settings.exposureSeconds), 0.025, accuracy: 0.0001)
      XCTAssertNil(PhotoCameraSettings(photo: Data([1, 2, 3])))
    }

    func testRunLogKeepsTheScanWithItsResult() throws {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      let row = OfflineCatalogRow(
        id: "example", name: "Card", set: "abc", collectorNumber: "7", artist: "", year: 2020,
        promo: false, odd: false, foil: nil)
      let choice = OfflineChoice(
        row: row, confident: true, nameScore: 1, nameMargin: 3, printingMargin: 3, listMark: nil, foil: true,
        verdict: .covered, foilStar: 0.6, goldBorder: .deep)
      OfflineRunLog(directory: directory).record(
        OfflineRecognition(
          choice: choice, text: OfflineText(), seconds: ["encode": 0.5],
          repeatMatch: OfflineSameScan.Match(card: 0.99, edge: 0.5), details: nil,
          replacement: OfflineReplacement(id: UUID(), reason: .hand)), jpeg: Data([1, 2]))
      let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      let image = try XCTUnwrap(files.first { $0.pathExtension == "jpg" })
      XCTAssertEqual(try Data(contentsOf: image), Data([1, 2]))
      let entry = try JSONSerialization.jsonObject(
        with: Data(contentsOf: image.deletingPathExtension().appendingPathExtension("json"))) as? [String: Any]
      XCTAssertEqual(entry?["id"] as? String, "example")
      XCTAssertEqual(entry?["replaced"] as? String, "hand")
      XCTAssertEqual(entry?["seconds"] as? [String: Double], ["encode": 0.5])
      XCTAssertEqual(entry?["foil"] as? Bool, true)
      XCTAssertEqual(entry?["foilStar"] as? Double, 0.6)
      XCTAssertEqual(entry?["goldBorder"] as? String, "deep")
      XCTAssertEqual(entry?["verdict"] as? String, "covered")
      XCTAssertEqual(entry?["repeatEdge"] as? Double, 0.5)
      XCTAssertEqual(entry?["repeated"] as? Bool, false)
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
