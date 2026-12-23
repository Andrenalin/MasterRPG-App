// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import ImageIO
import Observation
import PdfRPG

/// What the save step tells the screen: where it is, and each item it has made.
@MainActor
struct AdventurePdfSaveReporter {
    var tell: AdventurePdfProgressHandler
    /// A Photo, Map, Character, Table or the Adventure was saved.
    var made: @MainActor (AdventureReviewItem) -> Void

    init(tell: @escaping AdventurePdfProgressHandler = { _ in }, made: @escaping @MainActor (AdventureReviewItem) -> Void = { _ in }) {
        self.tell = tell
        self.made = made
    }

    func callAsFunction(_ progress: AdventurePdfProgress) {
        tell(progress)
    }
}

/// The steps of "New Adventure from PDF". The default steps use the real modules (see
/// `AdventureRootModel.pdfImportSteps`); tests replace them.
struct AdventurePdfImportSteps {
    /// The name, the text and the pictures of the PDF item. The items are described in the given language. Tells the progress
    /// page by page.
    var read: @MainActor (UUID, OutputLanguage, @escaping AdventurePdfProgressHandler) async throws -> PdfAdventureContent
    /// The language the PDF is written in, offered as the language of the items.
    var language: @MainActor (UUID) async -> OutputLanguage = { _ in .forCurrentLocale() }
    /// Saves the Adventure and returns its id with what was made, for the review. Nothing is saved before this step.
    /// Tells the progress picture by picture, and each item as it is made.
    var save: @MainActor (PdfAdventureContent, AdventurePdfSaveReporter) async -> AdventurePdfImportResult
    /// The name of a saved Adventure.
    var name: @MainActor (UUID) -> String
    /// The name of a PDF item, for the header of the screen.
    var title: @MainActor (UUID) -> String = { _ in "" }
    /// The name of a reference Character chosen as a template, for the choice on the screen.
    var templateName: @MainActor (UUID) -> String = { _ in "" }
    /// A renderer for the pages of the PDF, to show the one that is read. `nil` when the file is not available.
    var pages: @MainActor (UUID) async -> PdfPageSnapshotter? = { _ in nil }
    /// The review of a saved import; `nil` when there is none to show.
    var review: @MainActor (AdventurePdfReviewSession, PdfPageSnapshotter?) -> AdventurePdfReviewModel? = { _, _ in nil }
    /// How long the screen shows that everything is saved before the review comes.
    var completionPause: Duration = .seconds(1)
}

/// What the PDF showed so far, for the numbers on the screen of the run.
struct AdventurePdfFindings: Equatable {
    var pages = 0
    var words = 0
    var pictures = 0
    var sections = 0
    var maps = 0
    var tables = 0
    var characters = 0

    init() {}

    /// What the finished reading has: it replaces the running counts of pictures (the page by page count includes logos), the
    /// pages and the words stay.
    mutating func finishReading(_ content: PdfAdventureContent) {
        pages = max(pages, content.text.report.pages.count)
        sections = content.text.sections.count
        pictures = content.pictures.count
        maps = content.maps.maps.count
        tables = content.tables.count
        characters = content.creatures.creatures.count
    }
}

/// A picture that was taken from the PDF, small, for the strip on the screen of the run.
struct AdventurePdfThumbnail: Identifiable, Sendable {
    let id = UUID()
    let image: CGImage
    let page: Int?
}

/// Runs one import and tells the screen where it is. The screen has three parts that follow one another: the PDF is chosen,
/// the PDF is read and saved, the result is reviewed. `cancel` ends the run without saving anything, as long as nothing is
/// saved; after that the review comes.
@MainActor @Observable
final class AdventurePdfImportModel {
    enum Phase: Equatable {
        case idle
        /// The PDF is asked for.
        case choosing
        /// The PDF is chosen; the language of the items is asked for before it is read.
        case preparing
        case running
        /// The Adventure was saved and is checked. `hasWarnings`: the text checks found something that may make
        /// the text incomplete or out of order.
        case reviewing(adventureId: UUID, name: String, hasWarnings: Bool)
        case failed(String)
    }

    init(steps: AdventurePdfImportSteps) {
        self.steps = steps
    }

    private(set) var phase: Phase = .idle
    /// Names the screen of the current flow: a window opens for it.
    private(set) var flowId = UUID()
    /// What the last finished run made, for the review.
    private(set) var result: AdventurePdfReviewSession?
    /// The review of what the run made, in the phase `reviewing`.
    private(set) var review: AdventurePdfReviewModel?
    /// The PDF that is read, and its name for the header.
    private(set) var pdfId: UUID?
    private(set) var pdfTitle = ""
    /// The language the items are described in: the language of the PDF until the user picks another one.
    var language = OutputLanguage.forCurrentLocale()
    /// The language of the PDF is being detected; the choice waits for it.
    private(set) var isDetectingLanguage = false
    /// The reference Character the stat blocks are read into (its structure, as "New Character from PDF" does). Chosen before
    /// the PDF is read; none reads a stat block as it is.
    private(set) var templateId: UUID?

    /// The name of the chosen reference Character; empty when none is chosen.
    var templateName: String {
        templateId.map { steps.templateName($0) } ?? ""
    }

    /// Chooses the reference Character (`nil` takes the choice back).
    func chooseTemplate(_ itemId: UUID?) {
        templateId = itemId
    }
    /// Where the run is; `nil` until the first page has been reported.
    private(set) var progress: AdventurePdfProgress?
    /// Shows an Adventure in the app: set by the list that started the flow, since a window has no way to route.
    var openAdventure: (@MainActor (UUID) -> Void)?
    private var pendingAdventureId: UUID?

    // MARK: - What the run shows

    /// The page that is being read, or the page of the item that was made last.
    private(set) var scanSnapshot: PdfPageSnapshot?
    private(set) var scanPage: Int?
    /// Where the item that was made last is on the page.
    private(set) var scanAreas: [PdfPageArea] = []
    private(set) var findings = AdventurePdfFindings()
    /// A line Vision read from a picture, with its page.
    private(set) var recognizedText: (text: String, page: Int)?
    /// The pictures taken from the PDF, the newest last.
    private(set) var thumbnails: [AdventurePdfThumbnail] = []
    /// What was saved so far, the newest last.
    private(set) var madeItems: [AdventureReviewItem] = []
    /// Everything is saved and described; the review comes next.
    private(set) var isCompleted = false

    /// The step the screen shows while running.
    var stepTitle: String {
        if isCompleted { return String(localized: "Ready to review", bundle: .module) }
        switch progress?.step {
        case nil: return String(localized: "Reading the PDF", bundle: .module)
        case .readingText: return String(localized: "Reading the text", bundle: .module)
        case .readingImageText: return String(localized: "Recognizing text in pictures", bundle: .module)
        case .findingPictures: return String(localized: "Finding the pictures", bundle: .module)
        case .extractingPictures: return String(localized: "Extracting the pictures", bundle: .module)
        case .classifyingPictures: return String(localized: "Looking at the pictures", bundle: .module)
        case .readingTables: return String(localized: "Reading the tables", bundle: .module)
        case .savingPictures:
            return (progress?.total ?? 0) > 0 || !madeItems.isEmpty
                ? String(localized: "Saving what was found", bundle: .module)
                : String(localized: "Saving the adventure", bundle: .module)
        case .describing: return String(localized: "Describing the adventure", bundle: .module)
        }
    }

    /// 0...1 of the whole run, for the progress bar.
    var fractionCompleted: Double { isCompleted ? 1 : progress?.fraction ?? 0 }

    /// "3 of 12 pages" or "2 of 9 pictures"; `nil` when the step has nothing to count.
    var detail: String? {
        guard let progress, progress.total > 0, !isCompleted else { return nil }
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
    /// Tells a run from the one before it: a late report of a cancelled run must not change the next one.
    private var runId = UUID()
    /// The renderer of the pages of the PDF that is read; the review takes it over.
    private var pages: PdfPageSnapshotter?
    private var pageLoader: Task<Void, Never>?
    /// The thumbnails that are being decoded.
    private var thumbnailTasks: [UUID: Task<Void, Never>] = [:]
    private var wantedPage: Int?
    private var wantedAreas: [PdfPageArea] = []
    /// Nothing is saved before this; a cancel from then on goes on to the review.
    private var hasStartedSaving = false
    private static let maximumThumbnails = 16
    /// Long side of the page pictures of the run, in pixels.
    private static let pageSide = PdfPageSnapshot.runLongSide

    var isRunning: Bool { phase == .running }
    var isChoosing: Bool { phase == .choosing }
    var isPreparing: Bool { phase == .preparing }
    /// The screen of the flow is up.
    var isActive: Bool { phase != .idle }

    // MARK: - Flow

    /// "New Adventure from PDF": asks for the PDF. Ignored while a flow is up.
    func begin() {
        guard phase == .idle else { return }
        flowId = UUID()
        resetRun()
        templateId = nil
        phase = .choosing
    }

    /// The PDF is chosen: the language the items are described in is asked for, with the language of the PDF offered. `start`
    /// reads the PDF.
    func choosePdf(_ pdfId: UUID) {
        guard isChoosing else { return }
        resetRun()
        self.pdfId = pdfId
        pdfTitle = steps.title(pdfId)
        language = .forCurrentLocale()
        isDetectingLanguage = true
        phase = .preparing
        let id = UUID()
        runId = id
        // Taken out first: the weak `self` must not be held across the wait.
        let detectLanguage = steps.language
        task = Task { [weak self] in
            let detected = await detectLanguage(pdfId)
            guard let self, runId == id, isPreparing else { return }
            language = detected
            isDetectingLanguage = false
            task = nil
        }
    }

    /// Reads the PDF the user chose, describing the items in `language`.
    func start() {
        guard isPreparing, !isDetectingLanguage, let pdfId else { return }
        start(pdfId: pdfId)
    }

    func start(pdfId: UUID) {
        guard !isRunning else { return }
        task?.cancel()
        pageLoader?.cancel()
        pageLoader = nil
        pages = nil
        resetRun()
        self.pdfId = pdfId
        pdfTitle = steps.title(pdfId)
        phase = .running
        let id = UUID()
        runId = id
        task = Task { [weak self] in
            await self?.run(pdfId: pdfId, runId: id)
        }
    }

    /// Ends the choice or stops a running import. Nothing was saved yet, so nothing is left behind. Once the import is
    /// saving, the items exist: the run stops describing them and the review comes.
    func cancel() {
        switch phase {
        case .choosing, .preparing:
            close()
        case .running where hasStartedSaving:
            task?.cancel()
        case .running:
            close()
        case .failed:
            close()
        case .reviewing:
            // Deleting what the import made is asked for first (`discardImport`).
            isConfirmingDiscard = true
        case .idle:
            break
        }
    }

    /// The user asked to cancel the review: the screen asks before it deletes what the import made.
    var isConfirmingDiscard = false

    /// Done in the review: the items marked to be removed are deleted, the links of the Adventure are cleaned (links to what is
    /// gone leave, renamed items get their new name in the links), then the review ends and the Adventure is shown.
    func completeReview() async {
        // A change that is still being made (a Character or Map made from a Photo) finishes first; the user taps Done again.
        guard review?.isWorking != true else { return }
        await review?.removeMarked()
        review?.cleanLinks()
        finishReview()
    }

    /// Cancel in the review, confirmed: everything the import made is deleted and the screen closes.
    func discardImport() async {
        isConfirmingDiscard = false
        // The review is busy with a change: closing now would keep the import although the user asked to delete it. The screen
        // stays up, and the user asks again.
        guard review?.isWorking != true else { return }
        await review?.discardAll()
        close()
    }

    /// The review is done: the screen closes. With `opening` the new Adventure is shown once the screen has closed
    /// (`screenDidClose`).
    func finishReview(opening: Bool = true) {
        if opening, case .reviewing(let adventureId, _, _) = phase { pendingAdventureId = adventureId }
        close()
    }

    /// The screen (the full screen cover, the window) has closed: shows the Adventure when the review asked for it.
    func screenDidClose() {
        guard let adventureId = pendingAdventureId else { return }
        pendingAdventureId = nil
        openAdventure?(adventureId)
    }

    /// The window was closed by the user, not by the flow: a review keeps what was changed, anything else ends.
    ///
    /// A window that is closed while the items are being saved keeps what was made, like a window closed in the review does:
    /// the save does not stop for a cancel, so the Adventure and its items end up in the library with the links they were saved
    /// with, and no review is shown, since its window is gone and the flow is idle again (a new import can start). The user
    /// deletes them like any other item when they are not wanted.
    func windowDidClose() {
        switch phase {
        case .idle: break
        case .reviewing:
            // Items marked to be removed stay (only Done deletes them), but the links to what the review deleted already (the
            // rooms of a deleted Map) and the names of renamed items are cleaned like Done does.
            review?.cleanLinks()
            finishReview(opening: false)
        case .choosing, .preparing, .running, .failed: close()
        }
        screenDidClose()
    }

    /// The screen closes (by Cancel, Done, or its window): whatever is left of the flow is dropped.
    func close() {
        task?.cancel()
        task = nil
        pageLoader?.cancel()
        pageLoader = nil
        cancelThumbnails()
        runId = UUID()
        review = nil
        pages = nil
        phase = .idle
        isConfirmingDiscard = false
        resetRun()
    }

    private func resetRun() {
        isDetectingLanguage = false
        result = nil
        pdfId = nil
        pdfTitle = ""
        progress = nil
        scanSnapshot = nil
        scanPage = nil
        scanAreas = []
        findings = AdventurePdfFindings()
        recognizedText = nil
        thumbnails = []
        madeItems = []
        isCompleted = false
        hasStartedSaving = false
        wantedPage = nil
        wantedAreas = []
    }

    // MARK: - Run

    private func run(pdfId: UUID, runId id: UUID) async {
        do {
            // Opening a large or iCloud PDF takes a while: a run cancelled meanwhile must not hand its pages to the next one.
            let renderer = await steps.pages(pdfId)
            guard runId == id else { return }
            pages = renderer
            let tell: AdventurePdfProgressHandler = { [weak self] progress in
                // A late report of a cancelled run must not show up in the next one.
                guard let self, runId == id, isRunning else { return }
                receive(progress)
            }
            var content = try await steps.read(pdfId, language, tell)
            content = content.making(
                maps: PdfImportSelection.adventureMaps.isOn, characters: PdfImportSelection.adventureCharacters.isOn,
                tables: PdfImportSelection.adventureTables.isOn
            )
            content.templateId = templateId
            content.reusesExisting = PdfImportSettings.reusesExisting
            try Task.checkCancellation()
            try Self.requireText(content.text)
            guard runId == id else { return }

            findings.finishReading(content)
            hasStartedSaving = true
            let reporter = AdventurePdfSaveReporter(
                tell: tell,
                made: { [weak self] item in
                    guard let self, runId == id, isRunning else { return }
                    madeItems.append(item)
                    show(page: item.page, areas: item.areas.filter { $0.page == item.page })
                }
            )
            let saved = await steps.save(content, reporter)
            guard runId == id else { return }
            let adventureId = saved.adventureId
            let name = steps.name(adventureId)
            let session = AdventurePdfReviewSession(
                adventureId: adventureId, pdfId: pdfId, name: name, items: saved.items, language: content.language, templateId: content.templateId,
                reuse: saved.reuse, repointedLinks: saved.repointedLinks
            )
            result = session
            isCompleted = true
            // A moment to see that it is done; a cancel ends it.
            try? await Task.sleep(for: steps.completionPause)
            guard runId == id else { return }
            review = steps.review(session, pages)
            phase = .reviewing(adventureId: adventureId, name: name, hasWarnings: !content.text.report.blockingIssues.isEmpty)
        } catch is CancellationError {
            if runId == id, isRunning { close() }
        } catch {
            if runId == id { phase = .failed(error.localizedDescription) }
        }
        if runId == id { task = nil }
    }

    /// Takes in what a step tells: the bar, the page that is read, the numbers.
    private func receive(_ progress: AdventurePdfProgress) {
        self.progress = progress
        if progress.step == .readingText { findings.pages = max(findings.pages, progress.total) }
        if let page = progress.page { show(page: page) }
        switch progress.highlight {
        case .words(let count):
            findings.words += count
        case .recognized(let text):
            if let page = progress.page { recognizedText = (text, page) }
        case .pictures(let count):
            findings.pictures += count
        case .picture(let data):
            addThumbnail(of: data, page: progress.page)
        case nil:
            break
        }
    }

    // MARK: - Pages and pictures

    /// Shows `page`. While a page is rendered only the newest wish is kept, so a fast step shows some of its pages, not a
    /// queue of old ones.
    private func show(page: Int, areas: [PdfPageArea] = []) {
        wantedPage = page
        wantedAreas = areas
        guard pageLoader == nil else { return }
        let id = runId
        pageLoader = Task { [weak self] in
            await self?.loadWantedPages(runId: id)
        }
    }

    private func loadWantedPages(runId id: UUID) async {
        while runId == id, let page = wantedPage, !Task.isCancelled {
            let areas = wantedAreas
            wantedPage = nil
            if page == scanPage, scanSnapshot != nil {
                scanAreas = areas
                continue
            }
            guard let pages else { break }
            let snapshot = await pages.snapshot(pageNumber: page, longSide: Self.pageSide)
            guard runId == id else { return }
            // Shown even when another page is wanted by now: a fast step would never show one otherwise.
            if let snapshot, phase == .running {
                scanSnapshot = snapshot
                scanPage = page
                scanAreas = areas
            }
        }
        // A loader of a run that has ended must not drop the one of the next run.
        if runId == id { pageLoader = nil }
    }

    private func addThumbnail(of data: Data, page: Int?) {
        let id = runId
        let key = UUID()
        thumbnailTasks[key] = Task { [weak self] in
            let image = await Self.thumbnail(of: data)
            guard let self else { return }
            thumbnailTasks[key] = nil
            guard let image, !Task.isCancelled, runId == id else { return }
            thumbnails.append(AdventurePdfThumbnail(image: image, page: page))
            if thumbnails.count > Self.maximumThumbnails { thumbnails.removeFirst(thumbnails.count - Self.maximumThumbnails) }
        }
    }

    /// The decodes that are under way are of no use once the flow ends.
    private func cancelThumbnails() {
        for thumbnailTask in thumbnailTasks.values { thumbnailTask.cancel() }
        thumbnailTasks = [:]
    }

    /// A small picture of JPEG `data`, decoded off the caller's actor.
    @concurrent
    private static func thumbnail(of data: Data) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 400
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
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
