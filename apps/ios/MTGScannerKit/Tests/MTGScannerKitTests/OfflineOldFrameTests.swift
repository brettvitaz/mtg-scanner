#if DEBUG
  import XCTest

  @testable import MTGScannerKit

  final class OfflineOldFrameTests: XCTestCase {
    // MARK: - Reading the frame

    func testEachEditionIsToldByItsFrame() throws {
      for degrees in [-2.0, 0, 3] {
        let revised = try XCTUnwrap(OfflineOldFrame.read(card(OfflineOldFrame.revisedPicture, tilt: degrees)))
        XCTAssertTrue(revised.isRevised, "\(degrees): \(revised)")
        let unlimited = try XCTUnwrap(OfflineOldFrame.read(card(OfflineOldFrame.unlimitedPicture, tilt: degrees)))
        XCTAssertLessThan(unlimited.lead, -0.05, "\(degrees)")
        XCTAssertFalse(unlimited.isWhiteBordered, "\(degrees): \(unlimited)")
      }
    }

    func testABlackBorderIsNeverRevised() throws {
      let reading = try XCTUnwrap(OfflineOldFrame.read(card(OfflineOldFrame.revisedPicture, border: 40)))
      XCTAssertLessThan(reading.border, 110)
      XCTAssertFalse(reading.isWhiteBordered)
    }

    func testAPictureWithoutTheseLinesIsNeitherEdition() throws {
      let plain = OfflinePixels(rgba: [UInt8](repeating: 200, count: 244 * 340 * 4), width: 244, height: 340)
      XCTAssertFalse(try XCTUnwrap(OfflineOldFrame.read(plain)).isWhiteBordered)
      XCTAssertNil(OfflineOldFrame.read(OfflinePixels(rgba: [0, 0, 0, 0, 0, 0, 0, 0], width: 2, height: 1)))
    }

    // MARK: - Choosing the printing

    func testTheFrameSelectsRevisedOverOlderPrintings() throws {
      let choice = try choose([row("leb", 1993), row("2ed", 1993), row("3ed", 1994), row("4ed", 1995)], revised)
      XCTAssertEqual(choice.row.set, "3ed")
      XCTAssertTrue(choice.confident)
      XCTAssertEqual(choice.oldFrame, revised)
    }

    func testAnUnclearFrameLeavesTheCardUnsure() throws {
      let rows = [row("2ed", 1993), row("3ed", 1994)]
      for reading in [
        nil, reading(lead: 0.04), reading(lead: -0.2), reading(fit: 0.64), reading(border: 100)
      ] as [OfflineOldFrame.Reading?] {
        XCTAssertFalse(try choose(rows, reading).confident)
      }
    }

    /// Without an Unlimited printing, the white border is enough.
    func testAWhiteBorderSelectsRevisedOverABlackBorderedPrinting() throws {
      let rows = [row("arn", 1993), row("3ed", 1994)]
      let choice = try choose(rows, reading(lead: 0.01))
      XCTAssertEqual(choice.row.set, "3ed")
      XCTAssertTrue(choice.confident)
      XCTAssertFalse(try choose(rows, reading(lead: 0.1, border: 60)).confident)
    }

    /// Some cards got new art in Revised. Then the picture and the artist show which printing it isn't.
    func testTheFrameDoesNotOutweighOtherEvidence() throws {
      let old = [row("leb", 1993), row("2ed", 1993)]
      let newArt = try choose(old + [row("3ed", 1994, artist: "dan frazier")], revised, pictures: ["3ed": 0.6])
      XCTAssertEqual(newArt.row.set, "2ed")
      XCTAssertFalse(newArt.confident)
      let rows = old + [row("3ed", 1994)]
      // Revised prints no collector number.
      XCTAssertFalse(try choose(rows, revised, print: ["illus. © mark tedin", "123/350"]).confident)
      let unlike = try choose(rows, revised, pictures: ["leb": 0.5, "2ed": 0.5, "3ed": 0.5])
      XCTAssertFalse(unlike.confident)
      XCTAssertEqual(unlike.verdict, .unlisted)
    }

    /// From 4th Edition on, a year is printed, and the © before the artist's name is gone.
    func testTheFrameIsReadOnlyForCardsFromBeforeThePrintedYears() throws {
      let rows = [row("2ed", 1993), row("3ed", 1994), row("4ed", 1995)]
      for print in [["illus mark tedin"], ["illus. © mark tedin", "© 1995 wizards"], ["illus mark tedin", "wizards"]] {
        let choice = try choose(rows, revised, print: print)
        XCTAssertNil(choice.oldFrame, "\(print)")
      }
      XCTAssertNil(try choose([row("lea", 1993), row("2ed", 1993)], revised).oldFrame)
    }

    // MARK: - Helpers

    private let revised = OfflineOldFrame.Reading(fit: 0.75, lead: 0.1, border: 150)

    private func reading(fit: Double = 0.75, lead: Double = 0.1, border: Double = 150) -> OfflineOldFrame.Reading {
      OfflineOldFrame.Reading(fit: fit, lead: lead, border: border)
    }

    private func row(_ set: String, _ year: Int, artist: String = "mark tedin") -> OfflineCatalogRow {
      OfflineCatalogRow(
        id: set, name: "howling mine", set: set, collectorNumber: "248", artist: artist, year: year,
        promo: false, odd: false, foil: false)
    }

    private func choose(
      _ rows: [OfflineCatalogRow], _ reading: OfflineOldFrame.Reading?, print: [String] = ["illus. © mark tedin"],
      pictures: [String: Float] = [:]
    ) throws -> OfflineChoice {
      let title = OfflineTextLine(text: "howling mine", confidence: 1, x: 0.1, y: 0.92, width: 0.3, height: 0.04)
      let lines = print.enumerated().map { index, line in
        OfflineTextLine(text: line, confidence: 1, x: 0.1, y: 0.08 - 0.03 * Double(index), width: 0.3, height: 0.02)
      }
      let scores = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, pictures[$0.id] ?? 0.9) })
      return try OfflineChooser(catalog: rows, normalizer: OfflineTestSupport.normalizer()).choose(
        search: OfflineSearchResult(top: rows, scores: scores), text: OfflineText(full: [title] + lines),
        listMark: { nil }, oldFrame: { reading })
    }

    /// The average picture of an edition, turned by `tilt` degrees on a gray table. `border` recolors its border.
    private func card(_ picture: String, tilt: Double = 0, border: Float? = nil) throws -> OfflinePixels {
      let image = try XCTUnwrap(OfflineGrayImage(jpeg: XCTUnwrap(Data(base64Encoded: picture))))
      let width = image.width, height = image.height, angle = tilt * .pi / 180
      var rgba = [UInt8]()
      for y in 0..<height {
        for x in 0..<width {
          let across = Double(x) - 121.5, down = Double(y) - 169.5
          let sourceX = across * cos(angle) + down * sin(angle) + 121.5
          let sourceY = down * cos(angle) - across * sin(angle) + 169.5
          let isInside = (0...243).contains(sourceX) && (0...339).contains(sourceY)
          let isBorder = !(11...232).contains(sourceX) || !(13...326).contains(sourceY)
          let value = !isInside ? 120 : isBorder ? border ?? image.value(at: (sourceX, sourceY))
            : image.value(at: (sourceX, sourceY))
          rgba += [UInt8](repeating: UInt8(min(max(value, 0), 255)), count: 3) + [255]
        }
      }
      return OfflinePixels(rgba: rgba, width: width, height: height)
    }
  }
#endif
