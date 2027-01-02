import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class ResultsFinishIntegrationTests: ResultIntegrationTestCase {
    func testBulkFinishActionChangesAndSavesEachSelectedResult() async throws {
        let (context, first) = try resultFixture()
        let second = CollectionItem(from: first.toRecognizedCard())
        second.resultScanJPEG = first.resultScanJPEG
        context.insert(second)
        try context.save()
        let app = AppModel()
        app.modelContext = context
        var selectionBar: CardSelectionActionBar?
        let view = ResultsView(selection: [first.id, second.id], makeSelectionBar: { bar in
            selectionBar = bar
            return AnyView(bar)
        }).environment(app).environment(\.modelContext, context).modelContainer(context.container)
        let window = makeScanCountWindow(view: view)
        defer {
            closeScanCountWindow(window)
            selectionBar = nil
        }
        try await waitForResult { selectionBar != nil }
        XCTAssertFalse(try XCTUnwrap(selectionBar).isEmpty)
        try XCTUnwrap(XCTUnwrap(selectionBar).onToggleFoil)()
        try await waitForResult { first.foil && second.foil }
        XCTAssertEqual(try savedFinishes(context), [true, true])
    }

    // Removing the Results row's actual finish callback must fail this test.
    func testRowFinishActionChangesAndSavesTheCard() async throws {
        let (context, item) = try resultFixture()
        let app = AppModel()
        app.modelContext = context
        let view = ResultsView().environment(app).environment(\.modelContext, context)
            .modelContainer(context.container)
        let window = makeScanCountWindow(view: view)
        defer { closeScanCountWindow(window) }
        var coordinator: CardRowContextMenuCoordinator?
        try await waitForResult {
            coordinator = resultViews(in: window).flatMap(\.interactions)
                .compactMap { ($0 as? UIContextMenuInteraction)?.delegate as? CardRowContextMenuCoordinator }.first
            return coordinator != nil
        }
        let installed = try XCTUnwrap(coordinator)
        let menu = installed.actions.menu(isFoil: installed.item.foil)
        let group = try XCTUnwrap(menu.children.first as? UIMenu)
        let action = try XCTUnwrap(group.children.first { $0.title == "Set as Foil" } as? UIAction)
        let button = UIButton(type: .system)
        button.addAction(action, for: .touchUpInside)
        button.sendActions(for: .touchUpInside)
        try await waitForResult { item.foil }
        XCTAssertEqual(try savedFinishes(context), [true])
    }

    func testAFailedFinishChangeIsRolledBack() throws {
        let (context, item) = try resultFixture()
        XCTAssertThrowsError(try ResultCorrectionSave.toggleFoil(
            items: [item], context: context, commit: { throw URLError(.cannotWriteToFile) }
        ))
        XCTAssertFalse(item.foil)
        XCTAssertEqual(try savedFinishes(context), [false])
    }

    func testAFinishThatCouldNotBeSavedIsTakenBack() throws {
        let (context, item) = try resultFixture()
        try ResultCorrectionSave.setFinish(.etched, of: item, context: context)
        XCTAssertThrowsError(try ResultCorrectionSave.setFinish(
            .foil, of: item, context: context, commit: { throw URLError(.cannotWriteToFile) }
        ))
        XCTAssertEqual(item.finish, .etched)
        let saved = try ModelContext(context.container).fetch(FetchDescriptor<CollectionItem>())
        XCTAssertEqual(saved.map(\.finish), [.etched])
    }

    /// Read through a second context, which sees only what was saved.
    private func savedFinishes(_ context: ModelContext) throws -> [Bool] {
        try ModelContext(context.container).fetch(FetchDescriptor<CollectionItem>()).map(\.foil)
    }
}
