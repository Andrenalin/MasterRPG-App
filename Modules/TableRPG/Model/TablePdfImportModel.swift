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
    /// The Dice the import made for this Table (a Table of the same die may share it); `nil` without one, or with one the
    /// library had. Taking the import back deletes it (see `deleteUnusedDice`).
    public var madeDiceId: UUID?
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
    private let run = PdfImportRun<TablePdfImportOutcome>()
    /// The PDF is chosen; the import starts when the choice sheet has closed. SwiftUI does not
    /// present a sheet in the same transaction that dismisses another one.
    private var chosenPdfId: UUID?

    var isRunning: Bool { phase == .running }
    /// Cancel was asked for while the tables are saved: the run ends when they are.
    var isFinishing: Bool { run.isStopping }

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
        run.start { [weak self] id in
            try await self?.perform(pdfId: pdfId, id: id)
        } onEnd: { [weak self] result in
            self?.end(result)
        }
    }

    /// Stops a running import. Before the tables are saved nothing is left behind. While they are saved, the save finishes and
    /// the import ends with them. Once they are saved, Cancel only stops the descriptions and tags.
    func cancel() {
        run.cancel()
    }

    func dismissResult() {
        guard !isRunning else { return }
        phase = .idle
    }

    private func perform(pdfId: UUID, id: UUID) async throws {
        let tell: TablePdfProgressHandler = { [weak self] progress in
            // A late report of a cancelled run must not show up in the next one.
            guard let self, run.isCurrent(id), isRunning else { return }
            self.progress = progress
        }
        var content = try await steps.read(pdfId, tell)
        content.reusesExisting = PdfImportSettings.reusesExisting
        try Task.checkCancellation()
        guard !content.isEmpty else { throw ImportError.noTables }
        guard let outcome = try await run.save(id, { await steps.save(content) }) else { throw ImportError.notSaved }
        await run.afterSave(id) { await steps.addBookmarks(pdfId, outcome.tables) }
        await run.afterSave(id) {
            describing = (0, outcome.tables.count { $0.origin.isMade })
            await steps.describe(outcome) { [weak self] completed, total in
                guard let self, run.isCurrent(id), isRunning else { return }
                self.describing = (completed, total)
            }
        }
    }

    private func end(_ result: PdfImportRun<TablePdfImportOutcome>.Result) {
        describing = nil
        switch result {
        case .finished(let outcome): phase = .finished(outcome)
        case .failed(let error): phase = .failed(error.localizedDescription)
        case .cancelled: phase = .idle
        }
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
