#if DEBUG
  import XCTest
  @testable import MTGScannerKit

  final class OfflineReplacementTests: XCTestCase {
    func testAFlatPictureReplacesATiltedOneTakenCloserToTheCamera() {
      XCTAssertEqual(frame(width: 200, height: 280).replacement(of: frame(width: 254, height: 355)), .tilted)
    }

    func testAnotherCopyLyingAtTheSameHeightIsKept() {
      XCTAssertNil(frame(width: 200, height: 280).replacement(of: frame(width: 210, height: 294)))
    }

    func testATiltedCopyLandingOnAFlatOneIsKept() {
      XCTAssertNil(frame(width: 254, height: 355).replacement(of: frame(width: 200, height: 280)))
    }

    func testACleanPictureReplacesOneWithAFinger() {
      XCTAssertEqual(frame().replacement(of: frame(finger: true)), .hand)
    }

    func testAFingerOnTheLaterPictureReplacesNothing() {
      XCTAssertNil(frame(finger: true).replacement(of: frame()))
    }

    func testSkinTonesInTheArtAreNotAHand() {
      XCTAssertNil(frame(portrait: true).replacement(of: frame(portrait: true)))
    }

    func testAWarmerWhiteBalanceIsNotAHand() {
      XCTAssertNil(frame().replacement(of: frame(warmth: 45)))
    }

    func testOnlyTheLastAutomaticScanOfTheSameNameIsReplaced() {
      let tilted = frame(width: 254, height: 355), first = UUID()
      var last = OfflineLastScan()
      last.keep(name: "Storm Crow", scan: nil, frame: tilted, id: first)
      XCTAssertEqual(last.replacement(name: "Storm Crow", frame: frame())?.id, first)
      XCTAssertEqual(last.replacement(name: "Storm Crow", frame: frame())?.reason, .tilted)
      XCTAssertNil(last.replacement(name: "Wind Drake", frame: frame()))
      last.keep(name: "Storm Crow", scan: nil, frame: nil, id: UUID())
      XCTAssertNil(last.replacement(name: "Storm Crow", frame: frame()), "Manual captures are never replaced")
    }

    func testACopyThatLandedInBetweenProtectsTheFirst() {
      var last = OfflineLastScan()
      last.keep(name: "Storm Crow", scan: nil, frame: frame(width: 254, height: 355), id: UUID())
      last.protect()
      XCTAssertNil(last.replacement(name: "Storm Crow", frame: frame()))
    }

    private func frame(
      width: Int = 200, height: Int = 280, finger: Bool = false, portrait: Bool = false, warmth: Int = 0
    ) -> OfflineFrame {
      var rgba = [UInt8](repeating: 255, count: width * height * 4)
      for y in 0..<height {
        for x in 0..<width {
          let across = Double(x) / Double(width), down = Double(y) / Double(height)
          var color = across < 0.05 || across > 0.95 || down < 0.04 || down > 0.96 ? [20, 20, 22] : [190, 196, 200]
          let isArt = down > 0.12 && down < 0.55 && across > 0.1 && across < 0.9
          if isArt { color = [40, 90, 150] }
          if portrait && isArt && across > 0.4 { color = [200, 140, 115] }
          if finger && across > 0.6 && down > 0.7 { color = [200, 140, 115] }
          for channel in 0..<3 {
            let shift = channel == 0 ? warmth : channel == 2 ? -warmth : 0
            rgba[(y * width + x) * 4 + channel] = UInt8(clamping: color[channel] + shift)
          }
        }
      }
      return OfflineFrame(OfflinePixels(rgba: rgba, width: width, height: height))
    }
  }
#endif
