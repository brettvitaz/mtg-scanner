import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import MTGScannerKit

@MainActor
final class ResultEditorIntegrationTests: ResultIntegrationTestCase {
    // Removing CardDetailView's production save callback must fail this test.
    func testProductionEditorSaveChangesTheCardAndKeepsItsPicture() async throws {
        let (context, item) = try resultFixture()
        let scan = try XCTUnwrap(item.resultScanJPEG)
        let app = AppModel()
        app.modelContext = context
        let draft = CardEditDraft(card: item.toRecognizedCard())
        let window = try await editor(item, draft: draft, context: context, app: app)
        defer { closeEditorWindow(window) }
        draft.isFoil = true
        try activateToolbarButton(XCTUnwrap(resultToolbarButton(in: window, title: "Save")))
        try await waitForResult { item.foil }
        let saved = try XCTUnwrap(savedItem(context))
        XCTAssertTrue(saved.foil)
        XCTAssertEqual(saved.resultScanJPEG, scan)
    }

    /// The question that a changed card brings up, and discarding, need a real screen: see `CardFinishTests`.
    func testProductionEditorCancelAndUnchangedSaveLeaveTheCard() async throws {
        for (title, changed) in [("Cancel", true), ("Cancel", false), ("Save", false)] {
            let (context, item) = try resultFixture()
            let app = AppModel()
            app.modelContext = context
            let draft = CardEditDraft(card: item.toRecognizedCard())
            let window = try await editor(item, draft: draft, context: context, app: app)
            defer { closeEditorWindow(window) }
            draft.isFoil = changed
            try activateToolbarButton(XCTUnwrap(resultToolbarButton(in: window, title: title)))
            await Task.yield()
            XCTAssertFalse(item.foil)
            XCTAssertFalse(context.hasChanges)
            XCTAssertEqual(try savedItem(context)?.foil, false)
        }
    }

    func testProductionEditorFailedSaveKeepsEditorAndRollsBack() async throws {
        let (context, item) = try resultFixture()
        let app = AppModel()
        app.modelContext = context
        let draft = CardEditDraft(card: item.toRecognizedCard(), commit: { throw URLError(.cannotWriteToFile) })
        let window = try await editor(item, draft: draft, context: context, app: app)
        defer { closeEditorWindow(window) }
        draft.isFoil = true
        try activateToolbarButton(XCTUnwrap(resultToolbarButton(in: window, title: "Save")))
        XCTAssertNotNil(draft.errorMessage)
        XCTAssertNotNil(resultToolbarButton(in: window, title: "Save"))
        XCTAssertFalse(item.foil)
        XCTAssertEqual(try savedItem(context)?.foil, false)
    }

    /// Read through a second context, which sees only what was saved.
    private func savedItem(_ context: ModelContext) throws -> CollectionItem? {
        try ModelContext(context.container).fetch(FetchDescriptor<CollectionItem>()).first
    }

    private func editor(_ item: CollectionItem, draft: CardEditDraft, context: ModelContext,
                        app: AppModel) async throws -> UIWindow {
        let view = NavigationStack {
            CardDetailView(card: item.toRecognizedCard(), resultScope: true, editorDraft: draft)
        }.environment(app).environment(\.modelContext, context).modelContainer(context.container)
        let window = makeScanCountWindow(view: view)
        do {
            try await waitForResult { resultToolbarButton(in: window, title: "Edit") != nil }
            try activateToolbarButton(XCTUnwrap(resultToolbarButton(in: window, title: "Edit")))
            try await waitForResult { window.rootViewController?.presentedViewController != nil }
            let presented = try XCTUnwrap(window.rootViewController?.presentedViewController)
            // Headless package hosts present the controller without attaching its view to a scene.
            presented.view.frame = window.bounds
            window.addSubview(presented.view)
            presented.beginAppearanceTransition(true, animated: false)
            presented.endAppearanceTransition()
            presented.view.layoutIfNeeded()
            try await waitForResult { resultToolbarButton(in: window, title: "Save") != nil }
            return window
        } catch {
            closeEditorWindow(window)
            throw error
        }
    }
}

@MainActor
private func closeEditorWindow(_ window: UIWindow) {
    window.rootViewController?.dismiss(animated: false)
    closeScanCountWindow(window)
}
