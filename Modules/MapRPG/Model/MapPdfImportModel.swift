// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Observation
import PdfRPG

/// A Map that "New Map from PDF" made, with the level of the PDF it was read from (`AdventureMap.mapIndex`).
public struct MapPdfImportedMap: Sendable, Equatable {
    public init(
        id: UUID, name: String, mapIndex: Int, roomIds: [UUID] = [], photoId: UUID? = nil, page: Int? = nil,
        origin: ImportOrigin = .made, isPhotoReused: Bool = false
    ) {
        self.origin = origin
        self.isPhotoReused = isPhotoReused
        self.id = id
        self.name = name
        self.mapIndex = mapIndex
        self.roomIds = roomIds
        self.photoId = photoId
        self.page = page
    }

    /// The page of the PDF the map's level starts on (1-based).
    public var page: Int?

    /// Made by the import, or a Map of the library used for the level.
    public var origin: ImportOrigin
    /// The picture was a Photo of the library already.
    public var isPhotoReused: Bool

    public var id: UUID
    public var name: String
    public var mapIndex: Int
    /// The id of the entry each room became, in the order of `AdventureMap.rooms`.
    public var roomIds: [UUID] = []
    /// The Photo made of the map's picture: its background.
    public var photoId: UUID?
}

/// What a saved import made: the folder with the maps (when there are several) and the first of them, to go to.
struct MapPdfImportOutcome: Equatable {
    var folderId: UUID?
    var firstMapId: UUID
    var folderName: String
    var mapCount: Int
    /// Every map of the import, made or taken from the library, in the order of the PDF.
    var maps: [MapPdfImportedMap] = []
    /// The name of the PDF and the language it is written in: the maps and their Photos are described in it.
    var pdfName = ""
    var language = OutputLanguage.forCurrentLocale()
}

/// The steps of "New Map from PDF". The default steps use the real modules (see `MapRootModel.pdfImportSteps`); tests
/// replace them.
struct MapPdfImportSteps {
    /// The name of the PDF item and the maps found in it. Tells the progress page by page.
    var read: @MainActor (UUID, @escaping AdventurePdfProgressHandler) async throws -> PdfMapContent
    /// Saves the folder and the maps. Nothing is saved before this step.
    var save: @MainActor (PdfMapContent, @escaping AdventurePdfProgressHandler) async -> MapPdfImportOutcome?
}

/// Runs one import and tells the screen where it is. The PDF is chosen first; `cancel` ends the run without saving
/// anything.
@MainActor @Observable
final class MapPdfImportModel {
    enum Phase: Equatable {
        case idle
        case running
        case finished(MapPdfImportOutcome)
        case failed(String)
    }

    init(steps: MapPdfImportSteps) {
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
        case .readingTables, .savingPictures: String(localized: "Saving the maps", bundle: .module)
        case .describing: String(localized: "Describing the maps", bundle: .module)
        }
    }

    /// 0...1 of the whole run, for the progress bar.
    var fractionCompleted: Double { progress?.fraction ?? 0 }

    /// "3 of 12 pages" or "2 of 9 maps"; `nil` when the step has nothing to count.
    var detail: String? {
        guard let progress, progress.total > 0 else { return nil }
        switch progress.step {
        case .readingText, .readingImageText, .findingPictures, .readingTables:
            return String(localized: "\(progress.completed) of \(progress.total) pages", bundle: .module)
        case .extractingPictures, .classifyingPictures:
            return String(localized: "\(progress.completed) of \(progress.total) pictures", bundle: .module)
        case .savingPictures:
            return String(localized: "\(progress.completed) of \(progress.total) maps", bundle: .module)
        case .describing:
            return String(localized: "\(progress.completed) of \(progress.total) items", bundle: .module)
        }
    }

    private let steps: MapPdfImportSteps
    private var task: Task<Void, Never>?
    /// Tells the run that is current from one that was cancelled and has not ended yet.
    private var runId = UUID()
    /// The PDF is chosen; the import starts when the choice sheet has closed. SwiftUI does not
    /// present a sheet in the same transaction that dismisses another one.
    private var chosenPdfId: UUID?

    var isRunning: Bool { phase == .running }

    /// "New Map from PDF": asks for the PDF. Ignored while an import runs.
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
        let id = UUID()
        runId = id
        task = Task { [weak self] in
            await self?.run(pdfId: pdfId, id: id)
        }
    }

    /// Stops a running import. Nothing was saved yet, so nothing is left behind.
    func cancel() {
        task?.cancel()
        task = nil
        runId = UUID()
        if isRunning { phase = .idle }
    }

    func dismissResult() {
        guard !isRunning else { return }
        phase = .idle
    }

    private func run(pdfId: UUID, id: UUID) async {
        do {
            let tell: AdventurePdfProgressHandler = { [weak self] progress in
                // A late report of a cancelled run must not show up in the next one.
                guard let self, runId == id, isRunning else { return }
                self.progress = progress
            }
            var content = try await steps.read(pdfId, tell)
            content.reusesExisting = PdfImportSettings.reusesExisting
            try Task.checkCancellation()
            guard !content.isEmpty else { throw ImportError.noMaps }
            let outcome = await steps.save(content, tell)
            // The save does not poll for a cancel: a run that was cancelled meanwhile must not end the one that follows it.
            guard runId == id else { return }
            guard let outcome else { throw ImportError.notSaved }
            phase = .finished(outcome)
        } catch is CancellationError {
            if runId == id, isRunning { phase = .idle }
        } catch {
            if runId == id { phase = .failed(error.localizedDescription) }
        }
        if runId == id { task = nil }
    }

    enum ImportError: LocalizedError {
        case noMaps
        case notSaved

        var errorDescription: String? {
            switch self {
            case .noMaps:
                String(localized: "No maps were found in the PDF. A map is a picture next to the numbered rooms of a level.", bundle: .module)
            case .notSaved:
                String(localized: "The maps could not be saved.", bundle: .module)
            }
        }
    }
}

#endif
