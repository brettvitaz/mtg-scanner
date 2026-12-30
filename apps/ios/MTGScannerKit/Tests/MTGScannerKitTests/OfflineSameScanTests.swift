#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineSameScanTests: XCTestCase {
    func testAnUnmovedCardIsTheSameScanInADimmerNoisierPicture() throws {
      let match = try XCTUnwrap(try scan(brightness: 0.9, noise: 3).match(with: scan()))
      XCTAssertGreaterThan(match.edge, OfflineSameScan.edgeLimit)
      XCTAssertTrue(match.isSame)
    }

    func testTheWholePictureMayShift() throws {
      XCTAssertTrue(try XCTUnwrap(try scan(shift: 4).match(with: scan())).isSame)
    }

    func testAnotherCopyLandingDifferentlyIsKept() throws {
      let match = try XCTUnwrap(try scan(stackShift: 5).match(with: scan()))
      XCTAssertGreaterThan(match.card, 0.95, "The printed card itself is identical")
      XCTAssertFalse(match.isSame)
    }

    func testABlankPictureNeverMatches() throws {
      let blank = OfflinePixels(rgba: [UInt8](repeating: 90, count: 600 * 840 * 4), width: 600, height: 840)
      XCTAssertNil(try OfflineSameScan(blank).match(with: OfflineSameScan(blank)))
    }

    func testATinyPictureIsNotCompared() {
      let tiny = OfflinePixels(rgba: [UInt8](repeating: 90, count: 100 * 140 * 4), width: 100, height: 140)
      XCTAssertThrowsError(try OfflineSameScan(tiny))
    }

    func testOnlyTheLastKeptScanOfTheSameNameIsARepeat() throws {
      var last = OfflineLastScan()
      XCTAssertNil(last.match(name: "Storm Crow", scan: try scan()))
      last.keep(name: "Storm Crow", scan: try scan(), frame: nil, id: UUID())
      XCTAssertEqual(last.match(name: "Storm Crow", scan: try scan())?.isSame, true)
      XCTAssertNil(last.match(name: "Wind Drake", scan: try scan()))
      last.keep(name: "Wind Drake", scan: nil, frame: nil, id: UUID())
      XCTAssertNil(last.match(name: "Wind Drake", scan: try scan()))
    }

    /// A printed card over a textured stack. `stackShift` moves only what lies around the card.
    private func scan(
      shift: Int = 0, stackShift: Int = 0, brightness: Float = 1, noise: Int = 0
    ) throws -> OfflineSameScan {
      let width = 600, height = 840
      var rgba = [UInt8](repeating: 255, count: width * height * 4)
      for y in 0..<height {
        for x in 0..<width {
          let column = x + shift, row = y + shift
          let onCard = column > 24 && column < 580 && row > 34 && row < 806
          let value = onCard
            ? texture(column, row, seed: 1) : texture(column + stackShift, row + stackShift, seed: 2)
          let grain = noise == 0 ? 0 : Int(hash(x, y, 9) % UInt32(2 * noise + 1)) - noise
          let level = UInt8(clamping: Int(value * brightness) + grain)
          for channel in 0..<3 { rgba[(y * width + x) * 4 + channel] = level }
        }
      }
      return try OfflineSameScan(OfflinePixels(rgba: rgba, width: width, height: height))
    }

    /// Smooth random blobs, about 12 pixels across.
    private func texture(_ x: Int, _ y: Int, seed: Int) -> Float {
      let size = 12, column = (x + 120) / size, row = (y + 120) / size
      let right = Float((x + 120) % size) / Float(size), down = Float((y + 120) % size) / Float(size)
      let corner = { (i: Int, j: Int) in Float(self.hash(column + i, row + j, seed) % 200) + 20 }
      let top = corner(0, 0) * (1 - right) + corner(1, 0) * right
      let bottom = corner(0, 1) * (1 - right) + corner(1, 1) * right
      return top * (1 - down) + bottom * down
    }

    private func hash(_ x: Int, _ y: Int, _ seed: Int) -> UInt32 {
      var value = UInt32(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663 ^ seed &* 83_492_791)
      value = (value ^ (value >> 13)) &* 1_274_126_177
      return value ^ (value >> 16)
    }
  }
#endif
