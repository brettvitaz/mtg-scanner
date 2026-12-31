import SwiftData
import XCTest
@testable import MTGScannerKit

/// One confirmed copy confirms the row it joins, whichever side it comes from.
@MainActor
final class MergeConfidenceTests: XCTestCase {
    private typealias Fixture = CardListOperationTestFixtures

    /// Whether the row and the copies joining it are uncertain, and what the merged row must be.
    private let cases = [
        (row: true, copies: false, merged: false), (row: false, copies: true, merged: false),
        (row: true, copies: true, merged: true), (row: false, copies: false, merged: false)
    ]

    private func item(uncertain: Bool, quantity: Int = 1, in list: CardListReference? = nil,
                      context: ModelContext? = nil) -> CollectionItem {
        let item = Fixture.item(quantity, in: list, context: context)
        item.isPrintingUncertain = uncertain
        return item
    }

    func testAddingACardToAList() throws {
        for test in cases {
            let context = try Fixture.context()
            let row = item(uncertain: test.row, context: context)
            mergeOrInsert(item(uncertain: test.copies), into: [row], context: context)
            XCTAssertEqual(row.quantity, 2)
            XCTAssertEqual(row.isPrintingUncertain, test.merged, "\(test)")
        }
    }

    func testCopyingAndMovingCards() throws {
        for operation in CardTransferOperation.allCases {
            for test in cases {
                let context = try Fixture.context()
                let deck = Deck(name: "Target")
                context.insert(deck)
                let row = item(uncertain: test.row, in: .deck(deck), context: context)
                let source = item(uncertain: test.copies, context: context)
                _ = try CardTransfer.perform(rows: [CardTransferRow(item: source)], operation: operation,
                                             destination: .deck(deck), context: context)
                XCTAssertEqual(row.quantity, 2)
                XCTAssertEqual(row.isPrintingUncertain, test.merged, "\(operation) \(test)")
            }
        }
    }

    func testAddingAListAndUndoingIt() throws {
        for test in cases {
            let context = try Fixture.context()
            let target = Fixture.list()
            let tool = Fixture.list(.deck, name: "Tool")
            target.insert(in: context)
            tool.insert(in: context)
            let row = item(uncertain: test.row, in: target, context: context)
            _ = item(uncertain: test.copies, in: tool, context: context)
            try context.save()
            let plan = try Fixture.plan(target: target, tool: tool, operation: .add)
            let receipt = try CardListOperationPersistence().apply(plan, context: context, commit: context.save)
            XCTAssertEqual(row.quantity, 2)
            XCTAssertEqual(row.isPrintingUncertain, test.merged, "\(test)")
            try CardListOperationPersistence().undo(receipt, context: context, commit: context.save)
            XCTAssertEqual(row.quantity, 1)
            XCTAssertEqual(row.isPrintingUncertain, test.row, "Undo restores the mark: \(test)")
        }
    }

    func testDuplicateRowsInOneListAreCombined() throws {
        for test in cases {
            var target = Fixture.list().snapshot()
            target.items = [item(uncertain: test.row), item(uncertain: test.copies)].map(CardItemSnapshot.init)
            let plan = try CardListOperationPlanner().plan(
                target: target, toolItems: [], toolName: "Tool", operation: .add
            )
            XCTAssertEqual(plan.resultItems.map(\.quantity), [2])
            XCTAssertEqual(plan.resultItems.map(\.isPrintingUncertain), [test.merged], "\(test)")
        }
    }

    func testSubtractingConfirmedCopiesDoesNotConfirmTheRest() throws {
        var target = Fixture.list().snapshot()
        target.items = [CardItemSnapshot(item(uncertain: true, quantity: 3))]
        let plan = try CardListOperationPlanner().plan(
            target: target, toolItems: [CardItemSnapshot(item(uncertain: false))], toolName: "Tool",
            operation: .subtract
        )
        XCTAssertEqual(plan.resultItems.map(\.quantity), [2])
        XCTAssertEqual(plan.resultItems.map(\.isPrintingUncertain), [true])
    }

    func testConfirmingACardAfterAnOperationBlocksUndo() throws {
        let context = try Fixture.context()
        let target = Fixture.list()
        let tool = Fixture.list(.deck, name: "Tool")
        target.insert(in: context)
        tool.insert(in: context)
        let row = item(uncertain: true, in: target, context: context)
        _ = item(uncertain: true, in: tool, context: context)
        try context.save()
        let plan = try Fixture.plan(target: target, tool: tool, operation: .add)
        let receipt = try CardListOperationPersistence().apply(plan, context: context, commit: context.save)
        row.isPrintingUncertain = false
        XCTAssertThrowsError(
            try CardListOperationPersistence().undo(receipt, context: context, commit: context.save)
        )
        XCTAssertFalse(row.isPrintingUncertain)
    }
}
