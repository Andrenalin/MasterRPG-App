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
    /// The name and the text of the PDF item.
    var read: @MainActor (UUID) async throws -> PdfAdventureContent
    /// Saves the Adventure and returns its id. Nothing is saved before this step.
    var save: @MainActor (PdfAdventureContent) async -> UUID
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
    /// The sheet that asks for the PDF is shown.
    var isChoosing = false
    /// The step the screen shows while running.
    private(set) var stepTitle = ""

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
        stepTitle = String(localized: "Reading the PDF", bundle: .module)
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
            let content = try await steps.read(pdfId)
            try Task.checkCancellation()
            try Self.requireText(content.text)

            stepTitle = String(localized: "Saving the adventure", bundle: .module)
            let id = await steps.save(content)
            let report = content.text.report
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
