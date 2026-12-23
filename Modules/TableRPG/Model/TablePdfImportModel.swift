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
    /// What to check about the table (missing rolls, an entry without text), in the language of the app. Stays under the
    /// generated description.
    public var checks: [String] = []
    /// Made by the import, or a Table of the library used for it.
    public var origin = ImportOrigin.made
}

struct TablePdfImportOutcome: Equatable {
    var folderId: UUID?
    var firstTableId: UUID
    var folderName: String
    var tableCount: Int
    /// A table or list was read with something doubtful (missing rolls, an unclear die, an entry without text).
    var hasWarnings: Bool
    /// Every table of the import, made or taken from the library, dice tables first, then lists.
    var tables: [TablePdfImportedTable] = []
    /// The name of the PDF and the language it is written in: the tables are described in it.
    var pdfName = ""
    var language = OutputLanguage.forCurrentLocale()
}

/// The steps of "New Table from PDF". The default steps use the real modules (see
/// `TableRootModel.pdfImportSteps`); tests replace them.
struct TablePdfImportSteps {
    /// The name of the PDF item and the tables found in it. Tells the progress page by page.
    var read: @MainActor (UUID, @escaping TablePdfProgressHandler) async throws -> PdfTableContent
    /// Saves the folder and the tables. Nothing is saved before this step.
    var save: @MainActor (PdfTableContent) async -> TablePdfImportOutcome?
    /// Adds a bookmark for each table to the PDF (name and page of the table).
    var addBookmarks: @MainActor (UUID, [TablePdfImportedTable]) async -> Void = { _, _ in }
    /// Runs "Extract Information" on the saved tables (name, description and tags in the language of the PDF). Tells how many
    /// are done and the total. Stops early when the task is cancelled; what is written stays.
    var describe: @MainActor (TablePdfImportOutcome, @escaping @MainActor (Int, Int) -> Void) async -> Void = { _, _ in }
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
    /// How many tables have their description and tags, and how many there are; `nil` until the tables are saved.
    private(set) var describing: (completed: Int, total: Int)?

    /// The tables are saved and "Extract Information" runs on them.
    var isDescribing: Bool { describing != nil }

    /// 0...1 of the current step, for the progress bar.
    var fractionCompleted: Double {
        if let describing { return describing.total > 0 ? Double(describing.completed) / Double(describing.total) : 0 }
        return progress?.fraction ?? 0
    }

    /// "3 of 12 pages" or "3 of 12 tables"; `nil` until the first one has been reported.
    var detail: String? {
        if let describing, describing.total > 0 {
            return String(localized: "\(describing.completed) of \(describing.total) tables", bundle: .module)
        }
        guard let progress, progress.total > 0 else { return nil }
        return String(localized: "\(progress.completed) of \(progress.total) pages", bundle: .module)
    }

    private let steps: TablePdfImportSteps
    private var task: Task<Void, Never>?
    /// Tells the run that is current from one that was cancelled and has not ended yet.
    private var runId = UUID()
    /// The outcome of the save, while the tables are being described. Cancel ends with it then, because the tables exist.
    private var savedOutcome: TablePdfImportOutcome?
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
        describing = nil
        savedOutcome = nil
        let id = UUID()
        runId = id
        task = Task { [weak self] in
            await self?.run(pdfId: pdfId, id: id)
        }
    }

    /// Stops a running import. Before the tables are saved nothing is left behind. Once they are saved, Cancel only stops
    /// the descriptions and tags: the tables stay and the import is finished.
    func cancel() {
        task?.cancel()
        task = nil
        runId = UUID()
        guard isRunning else { return }
        if let savedOutcome {
            phase = .finished(savedOutcome)
        } else {
            phase = .idle
        }
        describing = nil
        savedOutcome = nil
    }

    func dismissResult() {
        guard !isRunning else { return }
        phase = .idle
    }

    private func run(pdfId: UUID, id: UUID) async {
        do {
            let tell: TablePdfProgressHandler = { [weak self] progress in
                // A late report of a cancelled run must not show up in the next one.
                guard let self, runId == id, isRunning else { return }
                self.progress = progress
            }
            var content = try await steps.read(pdfId, tell)
            content.reusesExisting = PdfImportSettings.reusesExisting
            try Task.checkCancellation()
            guard !content.isEmpty else { throw ImportError.noTables }
            let saved = await steps.save(content)
            // The save does not poll for a cancel: a run that was cancelled meanwhile must not touch the one that follows it.
            guard runId == id else { return }
            guard let outcome = saved else { throw ImportError.notSaved }
            // The tables exist from here on: a failure or a cancel below must not lose them.
            savedOutcome = outcome
            await steps.addBookmarks(pdfId, outcome.tables)
            guard runId == id else { return }
            describing = (0, outcome.tables.count { $0.origin.isMade })
            await steps.describe(outcome) { [weak self] completed, total in
                guard let self, runId == id, isRunning else { return }
                self.describing = (completed, total)
            }
            // Cancel has already ended the import with the saved tables.
            guard !Task.isCancelled, runId == id else { return }
            phase = .finished(outcome)
        } catch is CancellationError {
            if runId == id, isRunning { phase = .idle }
        } catch {
            if runId == id { phase = .failed(error.localizedDescription) }
        }
        guard runId == id else { return }
        describing = nil
        savedOutcome = nil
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
