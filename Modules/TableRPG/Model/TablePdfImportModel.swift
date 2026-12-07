// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Observation
import PdfRPG

/// What a saved import made: the folder with the tables and lists and the first of them, to go to.
/// A Table that "New Table from PDF" made, with the page of the PDF it was read from.
public struct TablePdfImportedTable: Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var page: Int
}

struct TablePdfImportOutcome: Equatable {
    var folderId: UUID?
    var firstTableId: UUID
    var folderName: String
    var tableCount: Int
    /// A table or list was read with something doubtful (missing rolls, an unclear die, an entry without text).
    var hasWarnings: Bool
    /// Every table that was made, dice tables first, then lists.
    var tables: [TablePdfImportedTable] = []
}

/// The steps of "New Table from PDF". The default steps use the real modules (see
/// `TableRootModel.pdfImportSteps`); tests replace them.
struct TablePdfImportSteps {
    /// The name of the PDF item and the tables found in it. Tells the progress page by page.
    var read: @MainActor (UUID, @escaping TablePdfProgressHandler) async throws -> PdfTableContent
    /// Saves the folder and the tables. Nothing is saved before this step.
    var save: @MainActor (PdfTableContent) async -> TablePdfImportOutcome?
}

/// Runs one import and tells the screen where it is. The PDF is chosen first; `cancel` ends the run
/// without saving anything.
@MainActor @Observable
final class TablePdfImportModel {
    enum Phase: Equatable {
        case idle
        case running
        case finished(TablePdfImportOutcome)
        case failed(String)
    }

    init(steps: TablePdfImportSteps) {
        self.steps = steps
    }

    private(set) var phase: Phase = .idle
    /// The sheet that asks for the PDF is shown.
    var isChoosing = false
    private(set) var progress: TablePdfProgress?

    /// 0...1 of the whole run, for the progress bar.
    var fractionCompleted: Double { progress?.fraction ?? 0 }

    /// "3 of 12 pages"; `nil` until the first page has been reported.
    var detail: String? {
        guard let progress, progress.total > 0 else { return nil }
        return String(localized: "\(progress.completed) of \(progress.total) pages", bundle: .module)
    }

    private let steps: TablePdfImportSteps
    private var task: Task<Void, Never>?
    /// The PDF is chosen; the import starts when the choice sheet has closed. SwiftUI does not
    /// present a sheet in the same transaction that dismisses another one.
    private var chosenPdfId: UUID?

    var isRunning: Bool { phase == .running }

    /// "New Table from PDF": asks for the PDF. Ignored while an import runs.
    func begin() {
        guard !isRunning else { return }
        chosenPdfId = nil
        isChoosing = true
    }

    /// The PDF is chosen; the sheet closes and the import starts.
    func choosePdf(_ pdfId: UUID) {
        guard isChoosing else { return }
        chosenPdfId = pdfId
        isChoosing = false
    }

    /// The choice sheet has finished closing: starts the import when a PDF was chosen.
    func sheetDidDismiss() {
        guard let pdfId = chosenPdfId else { return }
        chosenPdfId = nil
        start(pdfId: pdfId)
    }

    /// Ends the choice without starting.
    func cancelChoosing() {
        chosenPdfId = nil
        isChoosing = false
    }

    func start(pdfId: UUID) {
        guard !isRunning else { return }
        phase = .running
        progress = nil
        task = Task { [weak self] in
            await self?.run(pdfId: pdfId)
        }
    }

    /// Stops a running import. Nothing was saved yet, so nothing is left behind.
    func cancel() {
        task?.cancel()
        task = nil
        if isRunning { phase = .idle }
    }

    func dismissResult() {
        guard !isRunning else { return }
        phase = .idle
    }

    private func run(pdfId: UUID) async {
        do {
            let tell: TablePdfProgressHandler = { [weak self] progress in
                // A late report of a cancelled run must not show up in the next one.
                guard let self, isRunning else { return }
                self.progress = progress
            }
            let content = try await steps.read(pdfId, tell)
            try Task.checkCancellation()
            guard !content.isEmpty else { throw ImportError.noTables }
            guard let outcome = await steps.save(content) else { throw ImportError.notSaved }
            phase = .finished(outcome)
        } catch is CancellationError {
            if isRunning { phase = .idle }
        } catch {
            phase = .failed(error.localizedDescription)
        }
        task = nil
    }

    enum ImportError: LocalizedError {
        case noTables
        case notSaved

        var errorDescription: String? {
            switch self {
            case .noTables:
                String(localized: "No tables were found in the PDF.", bundle: .module)
            case .notSaved:
                String(localized: "The tables could not be saved.", bundle: .module)
            }
        }
    }
}

#endif
