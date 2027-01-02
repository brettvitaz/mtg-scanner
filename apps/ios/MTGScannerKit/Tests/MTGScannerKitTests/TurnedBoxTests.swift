import XCTest
@testable import MTGScannerKit

final class TurnedBoxTests: XCTestCase {
    /// The box of an upright card in a photo turned by 30 degrees.
    private let leaning: TurnedBox = {
        let card = CGSize(width: 400, height: 560), angle = CGFloat.pi / 6
        return TurnedBox(
            center: CGPoint(x: 500, y: 800),
            size: CGSize(
                width: card.width * cos(angle) + card.height * sin(angle),
                height: card.width * sin(angle) + card.height * cos(angle)
            ),
            degrees: 30
        )
    }()

    func testWholeCardCoversItsBoxInAnotherView() {
        let card = TurnedBox(center: leaning.center, size: CGSize(width: 400, height: 560), degrees: 0)

        XCTAssertEqual(leaning.share(coveredBy: card), 1, accuracy: 0.001)
    }

    func testPartOfTheCardDoesNotCoverItsBox() {
        let upperHalf = TurnedBox(
            center: CGPoint(x: 500, y: 660), size: CGSize(width: 400, height: 280), degrees: 0
        )

        XCTAssertLessThan(leaning.share(coveredBy: upperHalf), 0.7)
    }

    func testBoxElsewhereCoversNothing() {
        let other = TurnedBox(center: CGPoint(x: 2500, y: 800), size: CGSize(width: 400, height: 560), degrees: 0)

        XCTAssertEqual(leaning.share(coveredBy: other), 0)
    }
}
