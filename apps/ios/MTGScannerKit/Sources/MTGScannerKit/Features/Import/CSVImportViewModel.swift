import Foundation

@MainActor
@Observable
final class CSVImportViewModel {
    var rows: [CSVImportRow] = []
    var isLoading = false
    var errorMessage: String?
    var filename = ""
    var processedRows = 0
    private var skippedBatch: Set<Int> = []
    /// The rows changed by hand, as they were before that.
    private var originalRows: [Int: CSVImportRow] = [:]
    private var cache: [String: [CardPrinting]] = [:]

    var readyRows: [CSVImportRow] {
        rows.filter { !$0.isSkipped && $0.record != nil && $0.printing != nil }
    }
    var attentionRows: [CSVImportRow] {
        rows.filter { !$0.isSkipped && ($0.record == nil || $0.printing == nil) }
    }
    var skippedRows: [CSVImportRow] { rows.filter(\.isSkipped) }
    var bulkSkippedCount: Int { skippedBatch.count }
    var canUndoSkipAll: Bool { !isLoading && !skippedBatch.isEmpty }
    var skippedCount: Int { skippedRows.count }
    var readyQuantity: Int? { quantity(in: readyRows) }
    var totalQuantity: Int? { quantity(in: rows.filter { !$0.isSkipped }) }

    /// Whether closing would lose a printing picked by hand, or a row skipped or included by hand.
    var hasManualChoices: Bool {
        rows.contains { row in
            guard let original = originalRows[row.id] else { return false }
            return original.isSkipped != row.isSkipped || original.printing != row.printing
        }
    }

    private func quantity(in rows: [CSVImportRow]) -> Int? {
        var total = 0
        for row in rows {
            let sum = total.addingReportingOverflow(row.record?.quantity ?? 0)
            guard !sum.overflow else { return nil }
            total = sum.partialValue
        }
        return total
    }
    var canImport: Bool {
        !isLoading && (totalQuantity ?? 0) > 0 && rows.allSatisfy {
            $0.isSkipped || ($0.record != nil && $0.printing != nil)
        }
    }

    func load(url: URL, fetch: (String) async throws -> [CardPrinting]) async {
        skippedBatch = []
        originalRows = [:]
        filename = url.lastPathComponent
        errorMessage = nil
        rows = []
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await CSVImportService().read(url: url)
            try Task.checkCancellation()
            rows = loaded
            if rows.isEmpty { errorMessage = "The CSV has no card rows. Choose another file." }
            await resolve(fetch: fetch)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func resolve(fetch: (String) async throws -> [CardPrinting]) async {
        isLoading = true
        processedRows = 0
        defer { isLoading = false }
        for index in rows.indices {
            guard !Task.isCancelled else { return }
            if let record = rows[index].record, !rows[index].isSkipped, rows[index].printing == nil {
                await resolveRow(index, record: record, fetch: fetch)
            }
            processedRows += 1
        }
    }

    func choose(_ printing: CardPrinting, for rowID: Int) {
        guard let index = rows.firstIndex(where: { $0.id == rowID }), let record = rows[index].record,
              CSVPrintingResolver().supportsFinish(record, printing: printing) else { return }
        skippedBatch.remove(rowID)
        rememberOriginal(at: index)
        rows[index].printing = printing
        rows[index].issue = nil
        rows[index].isSkipped = false
    }

    func skipAllUnmatched() {
        guard !isLoading else { return }
        let ids = Set(attentionRows.map(\.id))
        guard !ids.isEmpty else { return }
        skippedBatch = ids
        for index in rows.indices where ids.contains(rows[index].id) {
            rememberOriginal(at: index)
            rows[index].isSkipped = true
        }
    }

    func undoSkipAllUnmatched() {
        guard canUndoSkipAll else { return }
        for index in rows.indices where skippedBatch.contains(rows[index].id) {
            rows[index].isSkipped = false
        }
        skippedBatch = []
    }

    func toggleSkip(_ rowID: Int) {
        guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
        skippedBatch.remove(rowID)
        rememberOriginal(at: index)
        rows[index].isSkipped.toggle()
    }

    private func rememberOriginal(at index: Int) {
        let row = rows[index]
        if originalRows[row.id] == nil { originalRows[row.id] = row }
    }

    private func resolveRow(
        _ index: Int, record: CSVImportRecord, fetch: (String) async throws -> [CardPrinting]
    ) async {
        do {
            let key = record.title.lowercased()
            let printings: [CardPrinting]
            if let cached = cache[key] { printings = cached } else {
                printings = try await fetch(record.title)
                try Task.checkCancellation()
                cache[key] = printings
            }
            guard !Task.isCancelled else { return }
            rows[index].printing = CSVPrintingResolver().resolve(record, among: printings)
            rows[index].issue = rows[index].printing == nil
                ? "Choose a printing. No unique match was found." : nil
        } catch is CancellationError {
            return
        } catch {
            rows[index].issue = error.localizedDescription
        }
    }
}
