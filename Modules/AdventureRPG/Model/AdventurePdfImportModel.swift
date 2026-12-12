// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Observation
import PdfRPG

/// The steps of "New Adventure from PDF". The default steps use the real modules (see
/// `AdventureRootModel.pdfImportSteps`); tests replace them.
struct AdventurePdfImportSteps {
    /// The name, the text and the pictures of the PDF item. Tells the progress page by page.
    var read: @MainActor (UUID, @escaping AdventurePdfProgressHandler) async throws -> PdfAdventureContent
    /// Saves the Adventure and returns its id with what was made, for the review. Nothing is saved before this step.
    /// Tells the progress picture by picture.
    var save: @MainActor (PdfAdventureContent, @escaping AdventurePdfProgressHandler) async -> AdventurePdfImportResult
    /// The name of a saved Adventure.
    var name: @MainActor (UUID) -> String
}

/// Runs one import and tells the screen where it is. The PDF is chosen first; `cancel` ends the run
/// without saving anything.
@MainActor @Observable
final class AdventurePdfImportModel {
    enum Phase: Equatable {
        case idle
        case running
        /// The Adventure was saved. `hasWarnings`: the text checks found something that may make
        /// the text incomplete or out of order.
        case finished(adventureId: UUID, name: String, hasWarnings: Bool)
        case failed(String)
    }

    init(steps: AdventurePdfImportSteps) {
        self.steps = steps
    }

    private(set) var phase: Phase = .idle
    /// What the last finished run made, for the review.
    private(set) var result: AdventurePdfReviewSession?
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
        case .readingTables: String(localized: "Reading the tables", bundle: .module)
        case .savingPictures:
            (progress?.total ?? 0) > 0
                ? String(localized: "Saving the pictures", bundle: .module)
                : String(localized: "Saving the adventure", bundle: .module)
        case .describing: String(localized: "Describing the adventure", bundle: .module)
        }
    }

    /// 0...1 of the whole run, for the progress bar.
    var fractionCompleted: Double { progress?.fraction ?? 0 }

    /// "3 of 12 pages" or "2 of 9 pictures"; `nil` when the step has nothing to count.
    var detail: String? {
        guard let progress, progress.total > 0 else { return nil }
        switch progress.step {
        case .readingText, .readingImageText, .findingPictures, .readingTables:
            return String(localized: "\(progress.completed) of \(progress.total) pages", bundle: .module)
        case .extractingPictures, .classifyingPictures, .savingPictures:
            return String(localized: "\(progress.completed) of \(progress.total) pictures", bundle: .module)
        case .describing:
            return String(localized: "\(progress.completed) of \(progress.total) items", bundle: .module)
        }
    }

    private let steps: AdventurePdfImportSteps
    private var task: Task<Void, Never>?
    /// The PDF is chosen; the import starts when the choice sheet has closed. SwiftUI does not
    /// present a sheet in the same transaction that dismisses another one.
    private var chosenPdfId: UUID?

    var isRunning: Bool { phase == .running }

    /// "New Adventure from PDF": asks for the PDF. Ignored while an import runs.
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
            let tell: AdventurePdfProgressHandler = { [weak self] progress in
                // A late report of a cancelled run must not show up in the next one.
                guard let self, isRunning else { return }
                self.progress = progress
            }
            let content = try await steps.read(pdfId, tell)
            try Task.checkCancellation()
            try Self.requireText(content.text)

            let saved = await steps.save(content, tell)
            let id = saved.adventureId
            let report = content.text.report
            result = AdventurePdfReviewSession(adventureId: id, pdfId: pdfId, name: steps.name(id), items: saved.items)
            phase = .finished(adventureId: id, name: steps.name(id), hasWarnings: !report.blockingIssues.isEmpty)
        } catch is CancellationError {
            if isRunning { phase = .idle }
        } catch {
            phase = .failed(error.localizedDescription)
        }
        task = nil
    }

    /// The text must have something to make an Adventure of. A scan and a PDF with a broken font
    /// encoding are told apart, since the user can do something about each.
    private static func requireText(_ text: AdventureText) throws {
        guard !text.sections.isEmpty else { throw ImportError.nothingRead }
        let issues = text.report.blockingIssues
        if issues.contains(.noTextLayer) { throw ImportError.scan }
        if issues.contains(.garbledEncoding) { throw ImportError.garbled }
    }

    enum ImportError: LocalizedError {
        case nothingRead
        case scan
        case garbled

        var errorDescription: String? {
            switch self {
            case .nothingRead:
                String(localized: "No text was found in the PDF.", bundle: .module)
            case .scan:
                String(localized: "The PDF has no text, it is probably a scan. Reading scans is not supported yet.", bundle: .module)
            case .garbled:
                String(localized: "The text of the PDF cannot be read: its characters are not stored as text.", bundle: .module)
            }
        }
    }
}

#endif
