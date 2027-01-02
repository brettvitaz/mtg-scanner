import SwiftData
import SwiftUI
import UIKit
import ViewInspector
import XCTest
@testable import MTGScannerKit

/// An applied list ends with one Done at the top right, and Undo below.
@MainActor
final class ListOperationDoneTests: XCTestCase {
    private typealias Fixture = CardListOperationTestFixtures

    func testApplyAListShowsDoneOnlyAfterApplying() async throws {
        let context = try Fixture.context()
        let model = try listModel(in: context)
        let window = makeScanCountWindow(view: CardListOperationView(target: model.target, viewModel: model)
            .environment(\.modelContext, context).environment(AppModel()))
        defer { closeScanCountWindow(window) }
        try await waitForFeedback { buttons(in: window).leading == ["Cancel"] }
        XCTAssertEqual(buttons(in: window).trailing, [])

        model.apply(context: context, commit: context.save)
        try await waitForFeedback { buttons(in: window).trailing == ["Done"] }
        XCTAssertEqual(buttons(in: window).leading, [])
    }

    func testAppliedImportHasDoneAndNoWayBackToItsRowsUntilUndone() async throws {
        let context = try Fixture.context()
        let model = try csvModel(in: context)
        var finished = false
        let window = makeScanCountWindow(view: NavigationStack(path: .constant([1])) {
            Text("Rows").navigationTitle("Import CSV").navigationDestination(for: Int.self) { _ in
                CSVOperationReviewScreen(viewModel: model) { finished = true }
            }
        }.environment(\.modelContext, context))
        defer { closeScanCountWindow(window) }
        try await waitForFeedback { bar(in: window)?.topItem?.title == "Review Changes" }
        XCTAssertEqual(buttons(in: window).trailing, [])
        XCTAssertEqual(bar(in: window)?.topItem?.hidesBackButton, false)

        model.apply(context: context, commit: context.save)
        try await waitForFeedback { buttons(in: window).trailing == ["Done"] }
        XCTAssertEqual(bar(in: window)?.topItem?.hidesBackButton, true)
        try activateFeedbackButton(XCTUnwrap(trailingItems(in: window).first))
        XCTAssertTrue(finished)

        model.undo(context: context, commit: context.save)
        try await waitForFeedback { bar(in: window)?.topItem?.hidesBackButton == false }
    }

    func testUndoIsOfferedOnlyUntilItIsUsed() throws {
        let context = try Fixture.context()
        let model = try listModel(in: context)
        let note = "Undo is available until you leave this screen."
        model.apply(context: context, commit: context.save)
        XCTAssertNoThrow(try CardListOperationReview(viewModel: model).inspect().find(text: note))

        XCTAssertTrue(model.isApplied)
        model.undo(context: context, commit: context.save)
        XCTAssertFalse(model.isApplied)
        let review = try CardListOperationReview(viewModel: model).inspect()
        XCTAssertNoThrow(try review.find(text: "Operation Undone"))
        XCTAssertThrowsError(try review.find(text: note))
    }

    func testFooterKeepsUndoWithoutDone() throws {
        let context = try Fixture.context()
        let model = try listModel(in: context)
        model.apply(context: context, commit: context.save)
        let footer = CardListOperationFooter(viewModel: model).environment(\.modelContext, context)
        XCTAssertThrowsError(try footer.inspect().find(button: "Done"))
        try footer.inspect().find(button: "Undo").tap()
        XCTAssertTrue(model.wasUndone)
    }

    private func listModel(in context: ModelContext) throws -> CardListOperationViewModel {
        let target = Fixture.list()
        let tool = Fixture.list(name: "sell")
        target.insert(in: context)
        tool.insert(in: context)
        Fixture.item(2, in: tool, context: context)
        try context.save()
        let model = CardListOperationViewModel(target: target)
        model.chooseTool(tool)
        return model
    }

    private func csvModel(in context: ModelContext) throws -> CardListOperationViewModel {
        let target = Fixture.list()
        target.insert(in: context)
        try context.save()
        let rows = try [CSVImportTestFixtures.row()]
        return CardListOperationViewModel(
            target: target, csvItems: try CSVImportPersistence().preparedItems(rows), csvName: "cards.csv"
        )
    }

    private func bar(in window: UIWindow) -> UINavigationBar? {
        func find(in view: UIView) -> UINavigationBar? {
            view as? UINavigationBar ?? view.subviews.lazy.compactMap(find).first
        }
        window.layoutIfNeeded()
        return find(in: window)
    }

    private func trailingItems(in window: UIWindow) -> [UIBarButtonItem] {
        bar(in: window)?.topItem.map(trailingBarButtons) ?? []
    }

    private func buttons(in window: UIWindow) -> (leading: [String], trailing: [String]) {
        let leading = bar(in: window)?.topItem?.leadingItemGroups.flatMap(\.barButtonItems) ?? []
        return (leading.compactMap(\.title), trailingItems(in: window).compactMap(\.title))
    }
}
