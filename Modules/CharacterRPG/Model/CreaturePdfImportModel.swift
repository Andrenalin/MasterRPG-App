// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Observation
import PdfRPG

/// A Character that "New Monsters & NPCs from PDF" made, with the stat block it was read from
/// (`AdventureCharacter.segmentIndex`).
public struct CharacterPdfImportedCreature: Sendable, Equatable {
    public init(
        id: UUID, name: String, segmentIndex: Int, photoId: UUID? = nil, page: Int? = nil, origin: ImportOrigin = .made,
        isPhotoReused: Bool = false
    ) {
        self.origin = origin
        self.isPhotoReused = isPhotoReused
        self.id = id
        self.name = name
        self.segmentIndex = segmentIndex
        self.photoId = photoId
        self.page = page
    }

    /// The page of the PDF the stat block is on (1-based).
    public var page: Int?

    /// Made by the import, or a Character of the library used for the creature.
    public var origin: ImportOrigin
    /// The portrait was a Photo of the library already.
    public var isPhotoReused: Bool

    public var id: UUID
    public var name: String
    public var segmentIndex: Int
    /// The Photo made of the creature's portrait; `nil` when the PDF has no picture of it.
    public var photoId: UUID?
}

/// What a saved import made: the folder with the Characters (when there are several) and the first of them, to go to.
struct CreaturePdfImportOutcome: Equatable {
    var folderId: UUID?
    var firstCharacterId: UUID
    var folderName: String
    /// Every Character that was made, in the order of the PDF.
    var creatures: [CharacterPdfImportedCreature]
    /// The name of the PDF and the language it is written in: the Characters and their portraits are described in it.
    var pdfName = ""
    var language = OutputLanguage.forCurrentLocale()

    var count: Int { creatures.count }
}

/// The steps of "New Monsters & NPCs from PDF". The default steps use the real modules (see
/// `CharacterRootModel.creaturePdfImportSteps`); tests replace them.
struct CreaturePdfImportSteps {
    /// The name of the PDF item and the stat blocks found in it. Tells the progress page by page.
    var read: @MainActor (UUID, @escaping AdventurePdfProgressHandler) async throws -> PdfCreatureContent
    /// Saves the folder and the Characters. Nothing is saved before this step.
    var save: @MainActor (PdfCreatureContent, @escaping AdventurePdfProgressHandler) async -> CreaturePdfImportOutcome?
    /// Runs "Extract Information" on the saved Characters and their portraits. Stops early when the task is cancelled; what
    /// is written stays.
    var describe: @MainActor (CreaturePdfImportOutcome, @escaping AdventurePdfProgressHandler) async -> Void = { _, _ in }
}

/// Runs one import and tells the screen where it is. The PDF is chosen first; `cancel` ends the run without saving
/// anything.
@MainActor @Observable
final class CreaturePdfImportModel {
    enum Phase: Equatable {
        case idle
        case running
        case finished(CreaturePdfImportOutcome)
        case failed(String)
    }

    init(steps: CreaturePdfImportSteps) {
        self.steps = steps
    }

    private(set) var phase: Phase = .idle
    /// The sheet that asks for the PDF is shown.
    var isChoosing = false
    /// Where the run is; `nil` until the first page has been reported.
    private(set) var progress: AdventurePdfProgress?

    /// The step the screen shows while running.
    var stepTitle: String {
        switch progress?.step {
        case nil: String(localized: "Reading the PDF", bundle: .module)
        case .readingText: String(localized: "Reading the text", bundle: .module)
        case .readingImageText: String(localized: "Recognizing text in pictures", bundle: .module)
        case .findingPictures: String(localized: "Finding the pictures", bundle: .module)
        case .extractingPictures: String(localized: "Extracting the pictures", bundle: .module)
        case .classifyingPictures: String(localized: "Looking at the pictures", bundle: .module)
        case .readingTables, .savingPictures: String(localized: "Saving the characters", bundle: .module)
        case .describing: String(localized: "Describing the characters", bundle: .module)
        }
    }

    /// 0...1 of the whole run, for the progress bar.
    var fractionCompleted: Double { progress?.fraction ?? 0 }

    /// "3 of 12 pages" or "2 of 9 characters"; `nil` when the step has nothing to count.
    var detail: String? {
        guard let progress, progress.total > 0 else { return nil }
        switch progress.step {
        case .readingText, .readingImageText, .findingPictures, .readingTables:
            return String(localized: "\(progress.completed) of \(progress.total) pages", bundle: .module)
        case .extractingPictures, .classifyingPictures:
            return String(localized: "\(progress.completed) of \(progress.total) pictures", bundle: .module)
        case .savingPictures:
            return String(localized: "\(progress.completed) of \(progress.total) characters", bundle: .module)
        case .describing:
            return String(localized: "\(progress.completed) of \(progress.total) items", bundle: .module)
        }
    }

    private let steps: CreaturePdfImportSteps
    private let run = PdfImportRun<CreaturePdfImportOutcome>()
    /// The PDF is chosen; the import starts when the choice sheet has closed. SwiftUI does not
    /// present a sheet in the same transaction that dismisses another one.
    private var chosenPdfId: UUID?

    var isRunning: Bool { phase == .running }
    /// Cancel was asked for while the Characters are saved: the run ends when they are.
    var isFinishing: Bool { run.isStopping }

    /// "New Monsters & NPCs from PDF": asks for the PDF. Ignored while an import runs.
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
        run.start { [weak self] id in
            try await self?.perform(pdfId: pdfId, id: id)
        } onEnd: { [weak self] result in
            self?.end(result)
        }
    }

    /// Stops a running import. Before the Characters are saved nothing is left behind. While they are saved, the save
    /// finishes and the import ends with them. Once they are saved, Cancel only stops the descriptions and tags.
    func cancel() {
        run.cancel()
    }

    func dismissResult() {
        guard !isRunning else { return }
        phase = .idle
    }

    private func perform(pdfId: UUID, id: UUID) async throws {
        let tell: AdventurePdfProgressHandler = { [weak self] progress in
            // A late report of a cancelled run must not show up in the next one.
            guard let self, run.isCurrent(id), isRunning else { return }
            self.progress = progress
        }
        var content = try await steps.read(pdfId, tell)
        content.reusesExisting = PdfImportSettings.reusesExisting
        try Task.checkCancellation()
        guard !content.isEmpty else { throw ImportError.noStatBlocks }
        guard let outcome = try await run.save(id, { await steps.save(content, tell) }) else { throw ImportError.notSaved }
        await run.afterSave(id) { await steps.describe(outcome, tell) }
    }

    private func end(_ result: PdfImportRun<CreaturePdfImportOutcome>.Result) {
        switch result {
        case .finished(let outcome): phase = .finished(outcome)
        case .failed(let error): phase = .failed(error.localizedDescription)
        case .cancelled: phase = .idle
        }
    }

    enum ImportError: LocalizedError {
        case noStatBlocks
        case notSaved

        var errorDescription: String? {
            switch self {
            case .noStatBlocks:
                String(localized: "No stat blocks were found in the PDF. A stat block is a run of values like “KÖR: 8 AGI: 7” under the name of a creature or person.", bundle: .module)
            case .notSaved:
                String(localized: "The characters could not be saved.", bundle: .module)
            }
        }
    }
}

#endif
