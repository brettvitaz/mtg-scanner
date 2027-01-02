import XCTest
@testable import MTGScannerKit

@MainActor
final class VerifySwipeTests: XCTestCase {
    func testSwipeDirections() {
        XCTAssertEqual(VerifySwipe(toward: CGSize(width: 1, height: 0)), .accept)
        XCTAssertEqual(VerifySwipe(toward: CGSize(width: -1, height: 0)), .reject)
        XCTAssertEqual(VerifySwipe(toward: CGSize(width: 0, height: -1)), .delete)
        XCTAssertNil(VerifySwipe(toward: .zero))
    }

    func testASwipeKeepsItsAxisAndIgnoresDown() {
        let diagonal = CGSize(width: 90, height: -300)
        XCTAssertEqual(VerifySwipe.drag(for: diagonal, isHorizontal: true), CGSize(width: 90, height: 0))
        XCTAssertEqual(VerifySwipe.drag(for: diagonal, isHorizontal: false), CGSize(width: 0, height: -300))
        XCTAssertEqual(VerifySwipe.drag(for: CGSize(width: 0, height: 200), isHorizontal: false), .zero)
    }

    func testADragMovesOnlyTheCardItStartedOn() {
        let first = UUID()
        let drag = VerifyDrag(cardID: first, translation: CGSize(width: 20, height: 5), startedOnPicture: false)
        let far = CGSize(width: 150, height: 5)
        XCTAssertEqual(drag.offset(for: far, current: first), CGSize(width: 150, height: 0))
        XCTAssertEqual(drag.offset(for: far, current: UUID()), .zero, "The next card was never looked at")
        XCTAssertEqual(drag.offset(for: far, current: nil), .zero)
    }

    func testOnlyADragFromThePictureCanDelete() {
        let card = UUID()
        let up = CGSize(width: 5, height: -200)
        let beside = VerifyDrag(cardID: card, translation: up, startedOnPicture: false)
        let onPicture = VerifyDrag(cardID: card, translation: up, startedOnPicture: true)
        XCTAssertEqual(beside.offset(for: up, current: card), .zero)
        XCTAssertEqual(onPicture.offset(for: up, current: card), CGSize(width: 0, height: -200))
    }

    func testDeletingTakesALongerSwipeThanDeciding() {
        XCTAssertEqual(VerifySwipe.accept.progress(of: CGSize(width: 100, height: 0)), 1)
        XCTAssertLessThan(VerifySwipe.delete.progress(of: CGSize(width: 0, height: -100)), 1)
        XCTAssertEqual(VerifySwipe.delete.progress(of: CGSize(width: 0, height: -160)), 1)
    }
}
