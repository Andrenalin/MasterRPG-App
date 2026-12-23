// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Observation
import PdfRPG

/// The steps of "New Character from PDF". The default steps use the real modules (see
/// `CharacterRootModel.pdfImportSteps`); tests replace them.
struct CharacterPdfImportSteps {
    /// The text, the name and value pairs and the portrait of the PDF item.
    var source: @MainActor (UUID, UUID?) async throws -> PdfSourceContent
    /// The groups and entries of the sheet's pairs, with the links and dice the library has. The
    /// second argument is the reference Character, when the user chose one: its words, order and
    /// tables are added to the common ones. The third asks the user which table holds a group's
    /// entries when the library has several and nothing tells them apart.
    var read: @MainActor (PdfSourceContent, UUID?, @escaping CharacterTableChooser) async -> CharacterImportResult
    /// Saves the Character and returns its id. Nothing is saved before this step.
    var save: @MainActor (CharacterImportResult, String, Data?) async -> UUID
    /// The name of a saved Character.
    var name: @MainActor (UUID) -> String
    /// Runs "Extract Information" on the saved Character and its portrait: name, description and tags in the language of the
    /// PDF. A cancel stops it; what is written stays.
    var describe: @MainActor (UUID, PdfSourceContent) async -> Void = { _, _ in }
    /// Whether `save` made the Character or used one of the library.
    var origin: @MainActor (UUID) -> ImportOrigin = { _ in .made }
}

/// Runs one import and tells the screen where it is. The PDF is chosen before `start`; `cancel`
/// ends the run without saving anything.
@MainActor @Observable
final class CharacterPdfImportModel {
    enum Phase: Equatable {
        case idle
        case running
        /// The Character was saved.
        case finished(characterId: UUID, name: String)
        case failed(String)
    }

    init(steps: CharacterPdfImportSteps) {
        self.steps = steps
    }

    /// The sheet that asks for the choice.
    enum Step: Equatable {
        case pdf
        /// The optional reference Character.
        case reference
    }

    private(set) var phase: Phase = .idle
    /// Where the choice is; `nil` when none is asked for.
    var step: Step?
    /// The step the screen shows while running.
    private(set) var stepTitle = ""
    /// The question the import waits for: which table holds the entries of a group.
    private(set) var tableChoice: CharacterTableChoice?
    private var tableAnswer: CheckedContinuation<UUID?, Never>?

    private let steps: CharacterPdfImportSteps
    private let run = PdfImportRun<UUID>()

    var isRunning: Bool { phase == .running }
    /// Cancel was asked for while the Character is saved: the run ends when it is.
    var isFinishing: Bool { run.isStopping }

    /// The choice is complete; the import starts when the choice sheet has closed. SwiftUI does
    /// not present a sheet in the same transaction that dismisses another one.
    private var chosenPdfId: UUID?
    private var pendingReferenceId: UUID?
    private var isReady = false

    /// "New Character from PDF": asks for the PDF. Ignored while an import runs.
    func begin() {
        guard !isRunning else { return }
        chosenPdfId = nil
        pendingReferenceId = nil
        isReady = false
        step = .pdf
    }

    /// The PDF is chosen; the same sheet goes on to ask for a reference Character.
    func choosePdf(_ pdfId: UUID) {
        guard step == .pdf else { return }
        chosenPdfId = pdfId
        step = .reference
    }

    /// The reference Character is chosen, or `nil` to read the sheet without one; the sheet
    /// closes and the import starts.
    func chooseReference(_ referenceId: UUID?) {
        guard step == .reference, chosenPdfId != nil else { return }
        pendingReferenceId = referenceId
        isReady = true
        step = nil
    }

    /// The choice sheet has finished closing: starts the import when the choice is complete.
    func sheetDidDismiss() {
        guard isReady, let pdfId = chosenPdfId else { return }
        isReady = false
        chosenPdfId = nil
        let referenceId = pendingReferenceId
        pendingReferenceId = nil
        start(pdfId: pdfId, referenceId: referenceId)
    }

    /// Ends the choice without starting.
    func cancelChoosing() {
        chosenPdfId = nil
        pendingReferenceId = nil
        isReady = false
        step = nil
    }

    func start(pdfId: UUID, referenceId: UUID? = nil) {
        guard !isRunning else { return }
        phase = .running
        stepTitle = String(localized: "Reading the PDF", bundle: .module)
        run.start { [weak self] id in
            try await self?.perform(pdfId: pdfId, referenceId: referenceId, id: id)
        } onEnd: { [weak self] result in
            self?.end(result)
        }
    }

    /// Stops a running import. Before the Character is saved nothing is left behind. While it is saved, the save finishes and
    /// the import ends with it. Once it is saved, Cancel only stops the description.
    func cancel() {
        run.cancel()
        answerTable(nil)
    }

    /// The user's answer to `tableChoice`: the table's id, or `nil` for no links in that group.
    func answerTable(_ tableId: UUID?) {
        tableChoice = nil
        let answer = tableAnswer
        tableAnswer = nil
        answer?.resume(returning: tableId)
    }

    /// Waits for the user to choose one of the tables.
    private func askTable(_ choice: CharacterTableChoice, run id: UUID) async -> UUID? {
        // A run that was cancelled must not put its question into the one that follows it.
        guard run.isCurrent(id), isRunning, !Task.isCancelled else { return nil }
        // A cancelled task answers "no links" itself: the continuation must be resumed exactly once, whoever cancels.
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                tableAnswer = continuation
                tableChoice = choice
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.answerTable(nil) }
        }
    }

    /// Whether the Character the import ended with was made or was in the library.
    func origin(of characterId: UUID) -> ImportOrigin {
        steps.origin(characterId)
    }

    func dismissResult() {
        guard !isRunning else { return }
        phase = .idle
    }

    private func perform(pdfId: UUID, referenceId: UUID?, id: UUID) async throws {
        let content = try await steps.source(pdfId, referenceId)
        try Task.checkCancellation()
        guard !content.pairs.isEmpty else { throw ImportError.nothingRead }

        stepTitle = String(localized: "Linking table entries", bundle: .module)
        let result = await steps.read(content, referenceId) { [weak self] choice in
            await self?.askTable(choice, run: id)
        }
        // A cancel during the read must not save.
        try Task.checkCancellation()
        guard result.entryCount > 0 else { throw ImportError.nothingRead }

        stepTitle = String(localized: "Saving the character", bundle: .module)
        let saved = try await run.save(id) { await steps.save(result, content.name, content.portraitImageData) }
        guard let characterId = saved else { return }
        await run.afterSave(id) {
            stepTitle = String(localized: "Describing the character", bundle: .module)
            await steps.describe(characterId, content)
        }
    }

    private func end(_ result: PdfImportRun<UUID>.Result) {
        switch result {
        case .finished(let characterId): phase = .finished(characterId: characterId, name: steps.name(characterId))
        case .failed(let error): phase = .failed(error.localizedDescription)
        case .cancelled: phase = .idle
        }
    }

    enum ImportError: LocalizedError {
        case nothingRead

        var errorDescription: String? {
            switch self {
            case .nothingRead:
                String(localized: "No written values were found on the PDF. A handwritten sheet is not supported.", bundle: .module)
            }
        }
    }
}

#endif
