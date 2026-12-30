// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG
import Observation
import PdfRPG

/// What the save step tells the screen: each item it has made and how far the descriptions are.
@MainActor
struct RulePdfSaveReporter {
    /// A Rule or Table was saved.
    var made: @MainActor (RuleReviewItem) -> Void = { _ in }
    /// How many items have their description and tags, and how many there are.
    var describing: @MainActor (Int, Int) -> Void = { _, _ in }
    /// The item that is described now and its page.
    var describingItem: @MainActor (UUID, Int?) -> Void = { _, _ in }
}

/// The steps of "New Rule from PDF". The default steps use the real modules (see `RuleRootModel.pdfImportSteps`); tests
/// replace them.
struct RulePdfImportSteps {
    /// The name, text, tables and rule chapters of the PDF item. Tells the progress page by page.
    var read: @MainActor (UUID, OutputLanguage, @escaping AdventurePdfProgressHandler) async throws -> PdfRuleContent
    /// The language the PDF is written in, offered as the language of the items.
    var language: @MainActor (UUID) async -> OutputLanguage = { _ in .forCurrentLocale() }
    /// The steps of a chapter. Throws a `RulePdfStepError` when the model cannot write them.
    var write: @MainActor (RulePdfChapter, [RulePdfTableName], OutputLanguage, AdventureWriterModel) async throws -> RulePdfDraft
    /// The models this device can use.
    var availableModels: @MainActor () -> [AdventureWriterModel] = { AdventureWriterModel.available }
    /// Which of the Tables may become list Rules, with those proposed for it; `nil` asks nothing.
    var listChoice: @MainActor (PdfRuleContent) -> CharacterRuleListImportChoice? = { _ in nil }
    /// The first step of the save: the Tables, the Rules and the blueprint of the monsters. Nothing is saved before it.
    var save: @MainActor (
        PdfRuleContent, [RulePdfWrittenChapter], CharacterRuleListImportChoice?, RulePdfSaveReporter
    ) async -> RulePdfSavedRules
    /// The second step: the monsters, unless they were skipped, and the descriptions. Gives everything that was saved.
    var finish: @MainActor (RulePdfSavedRules, PdfRuleContent, Bool, RulePdfSaveReporter) async -> RulePdfImportResult
    /// The name of a PDF item, for the header of the screen.
    var title: @MainActor (UUID) -> String = { _ in "" }
    /// A renderer for the pages of the PDF. `nil` when the file is not available.
    var pages: @MainActor (UUID) async -> PdfPageSnapshotter? = { _ in nil }
    /// The review of a saved import.
    var review: @MainActor (RulePdfReviewSession, PdfPageSnapshotter?) -> RulePdfReviewModel? = { _, _ in nil }
    /// How long the screen shows that everything is saved before the review comes.
    var completionPause: Duration = .seconds(1)
}

/// What the PDF showed so far, for the numbers on the screen of the run.
struct RulePdfFindings: Equatable {
    var pages = 0
    var words = 0
    var tables = 0
    var characters = 0
    var chapters = 0
}

/// Something the user should know about a finished import.
enum RulePdfImportNote: Hashable, Sendable {
    case missingChapter(RulePdfChapterKind)
    case plainText(RulePdfPlainReason)
    case cutChapter(RulePdfChapterKind)
    /// The text checks found something that may make the text incomplete or out of order.
    case textWarnings
}

/// Runs one import and tells the screen where it is. The screen has three parts that follow one another: the PDF is chosen,
/// the PDF is read and saved, the result is reviewed. `cancel` ends the run without saving anything, as long as nothing is
/// saved; after that the review comes.
@MainActor @Observable
final class RulePdfImportModel {
    enum Phase: Equatable {
        case idle
        /// The PDF is asked for.
        case choosing
        /// The PDF is chosen; the language of the items is asked for before it is read.
        case preparing
        case running
        /// The PDF is read; which of its Tables become list Rules is asked for before anything is saved.
        case choosingLists
        /// The Tables and Rules are saved; the blueprint is changed before the monsters are added as copies of it.
        case editingBlueprint
        /// The items were saved and are checked.
        case reviewing
        case failed(String)
    }

    /// What the run is doing.
    enum Stage: Equatable {
        case reading(AdventurePdfProgress?)
        case writing(completed: Int, total: Int)
        case saving
        case addingMonsters
        case describing(completed: Int, total: Int)
        case completed
    }

    init(steps: RulePdfImportSteps) {
        self.steps = steps
    }

    private(set) var phase: Phase = .idle
    private(set) var stage: Stage = .reading(nil)
    /// Names the screen of the current flow: a window opens for it.
    private(set) var flowId = UUID()
    /// The review of what the run made, in the phase `reviewing`.
    private(set) var review: RulePdfReviewModel?
    private(set) var notes: [RulePdfImportNote] = []
    /// The Tables that may become list Rules, in the phase `choosingLists`.
    private(set) var listChoice: CharacterRuleListImportChoice?
    /// The blueprint Character that is changed, in the phase `editingBlueprint`.
    private(set) var blueprintId: UUID?
    /// The run waits on this for the choice of the lists or for the blueprint.
    @ObservationIgnored private var pause: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var addsMonsters = true
    /// The PDF that is read, and its name for the header.
    private(set) var pdfId: UUID?
    private(set) var pdfTitle = ""
    /// The language the items are written in: the language of the PDF until the user picks another one.
    var language = OutputLanguage.forCurrentLocale()
    /// The language of the PDF is being detected; the choice waits for it.
    private(set) var isDetectingLanguage = false
    /// The models this device can use, asked when a PDF is chosen.
    private(set) var availableModels: [AdventureWriterModel] = []
    /// What the user picked; it stays for the next import.
    private var pickedModel: AdventureWriterModel?
    /// The model that writes the steps: the one the user picked, else the best one there is.
    var stepModel: AdventureWriterModel {
        get {
            if let pickedModel, availableModels.contains(pickedModel) { return pickedModel }
            return availableModels.contains(.privateCloud) ? .privateCloud : .onDevice
        }
        set { pickedModel = newValue }
    }
    /// Shows a Rule in the app: set by the list that started the flow, since a window has no way to route.
    var openRule: (@MainActor (UUID) -> Void)?
    private var pendingRuleId: UUID?

    // MARK: - What the run shows

    private(set) var scanSnapshot: PdfPageSnapshot?
    private(set) var scanPage: Int?
    private(set) var scanAreas: [PdfPageArea] = []
    private(set) var findings = RulePdfFindings()
    /// What was saved so far, the newest last.
    private(set) var madeItems: [RuleReviewItem] = []
    /// The one of `madeItems` whose description is written now.
    private(set) var describingItemId: UUID?

    /// The setting of the switch "Describe What Is Made"; on until the user turns it off.
    static let describesKey = "rulePdfImportDescribes"

    var isCompleted: Bool { stage == .completed }

    var stepTitle: String {
        switch stage {
        case .completed: return String(localized: "Ready to review", bundle: .module)
        case .writing: return String(localized: "Writing the rules", bundle: .module)
        case .saving: return String(localized: "Saving what was found", bundle: .module)
        case .addingMonsters: return String(localized: "Adding the monsters", bundle: .module)
        case .describing: return String(localized: "Describing what was made", bundle: .module)
        case .reading(let progress):
            switch progress?.step {
            case .readingImageText: return String(localized: "Recognizing text in pictures", bundle: .module)
            case .readingTables: return String(localized: "Reading the tables", bundle: .module)
            case .readingText: return String(localized: "Reading the text", bundle: .module)
            case .findingPictures: return String(localized: "Finding the pictures", bundle: .module)
            case .extractingPictures: return String(localized: "Extracting the pictures", bundle: .module)
            case .classifyingPictures: return String(localized: "Looking at the pictures", bundle: .module)
            default: return String(localized: "Reading the PDF", bundle: .module)
            }
        }
    }

    /// 0...1 of the whole run, for the progress bar. Reading is the long part.
    var fractionCompleted: Double {
        func share(_ completed: Int, _ total: Int) -> Double {
            total > 0 ? min(1, Double(completed) / Double(total)) : 0
        }
        switch stage {
        case .reading(let progress):
            guard let progress else { return 0 }
            let part = share(progress.completed, progress.total)
            return switch progress.step {
            case .readingText: 0.08 * part
            // Only for a book whose headings are pictures.
            case .readingImageText: 0.08 + 0.3 * part
            case .readingTables: 0.38 + 0.14 * part
            case .findingPictures: 0.52 + 0.04 * part
            case .extractingPictures: 0.56 + 0.06 * part
            case .classifyingPictures: 0.62 + 0.03 * part
            default: 0.65
            }
        case .writing(let completed, let total): return 0.65 + 0.15 * share(completed, total)
        case .saving: return 0.82
        case .addingMonsters: return 0.83
        case .describing(let completed, let total): return 0.84 + 0.16 * share(completed, total)
        case .completed: return 1
        }
    }

    /// "3 of 12 pages" or "1 of 2 chapters"; `nil` when the step has nothing to count.
    var detail: String? {
        switch stage {
        case .reading(let progress):
            guard let progress, progress.total > 0 else { return nil }
            switch progress.step {
            case .extractingPictures, .classifyingPictures:
                return String(localized: "\(progress.completed) of \(progress.total) pictures", bundle: .module)
            default:
                return String(localized: "\(progress.completed) of \(progress.total) pages", bundle: .module)
            }
        case .writing(let completed, let total) where total > 0:
            return String(localized: "\(completed) of \(total) chapters", bundle: .module)
        case .describing(let completed, let total) where total > 0:
            return String(localized: "\(completed) of \(total) items", bundle: .module)
        default:
            return nil
        }
    }

    /// What a run saved, for the review.
    private struct Saved {
        var content: PdfRuleContent
        var written: [RulePdfWrittenChapter]
        var result: RulePdfImportResult
    }

    /// What a step of the save leaves for the review; `nil` while nothing is saved.
    private func outcome(_ content: PdfRuleContent, _ written: [RulePdfWrittenChapter], _ result: RulePdfImportResult) -> Saved? {
        result.items.isEmpty ? nil : Saved(content: content, written: written, result: result)
    }

    private let steps: RulePdfImportSteps
    private let run = PdfImportRun<Saved>()
    /// The detection of the language while the choice is up.
    private var detection: Task<Void, Never>?
    private var detectionId = UUID()
    private var pages: PdfPageSnapshotter?
    private var pageLoader: Task<Void, Never>?
    private var wantedPage: Int?
    private var wantedAreas: [PdfPageArea] = []

    var isRunning: Bool { phase == .running }
    var isChoosing: Bool { phase == .choosing }
    var isPreparing: Bool { phase == .preparing }
    var isReviewing: Bool { phase == .reviewing }
    /// The screen of the flow is up.
    var isActive: Bool { phase != .idle }

    // MARK: - Flow

    /// "New Rule from PDF": asks for the PDF. Ignored while a flow is up.
    func begin() {
        guard phase == .idle else { return }
        flowId = UUID()
        resetRun()
        phase = .choosing
    }

    /// The PDF is chosen: the language of the items is asked for, with the language of the PDF offered.
    func choosePdf(_ pdfId: UUID) {
        guard isChoosing else { return }
        resetRun()
        self.pdfId = pdfId
        pdfTitle = steps.title(pdfId)
        language = .forCurrentLocale()
        availableModels = steps.availableModels()
        isDetectingLanguage = true
        phase = .preparing
        let id = UUID()
        detectionId = id
        // Taken out first: the weak `self` must not be held across the wait.
        let detectLanguage = steps.language
        detection?.cancel()
        detection = Task { [weak self] in
            let detected = await detectLanguage(pdfId)
            guard let self, detectionId == id, isPreparing else { return }
            language = detected
            isDetectingLanguage = false
            detection = nil
        }
    }

    /// Reads the PDF the user chose.
    func start() {
        guard isPreparing, !isDetectingLanguage, let pdfId else { return }
        start(pdfId: pdfId)
    }

    func start(pdfId: UUID) {
        guard !isRunning, phase != .choosingLists, phase != .editingBlueprint else { return }
        detection?.cancel()
        detectionId = UUID()
        pageLoader?.cancel()
        pageLoader = nil
        resetRun()
        self.pdfId = pdfId
        pdfTitle = steps.title(pdfId)
        availableModels = steps.availableModels()
        phase = .running
        // The save goes on to the descriptions, which a Cancel stops; what is saved comes to the review.
        run.start(cancelsSave: true) { [weak self] id in
            try await self?.perform(pdfId: pdfId, runId: id)
        } onEnd: { [weak self] result in
            self?.end(result, pdfId: pdfId)
        }
    }

    /// Ends the choice or stops a running import. Nothing was saved yet, so nothing is left behind. Once the import is
    /// saving, the items exist: the run stops describing them and the review comes.
    func cancel() {
        switch phase {
        case .choosing, .preparing, .failed, .choosingLists:
            close()
        case .running where run.hasBegunSaving:
            run.cancel()
        case .running:
            close()
        case .editingBlueprint:
            // The Rules are saved: the run ends here, and they come to the review without monsters.
            run.cancel()
            resumeRun()
        case .reviewing:
            // Deleting what the import made is asked for first (`discardImport`).
            isConfirmingDiscard = true
        case .idle:
            break
        }
    }

    /// The user asked to cancel the review: the screen asks before it deletes what the import made.
    var isConfirmingDiscard = false

    /// Done in the review: the items marked to be removed are deleted, the links of the Rules follow, the screen closes and
    /// the first Rule is shown.
    func completeReview() async {
        guard review?.isWorking != true else { return }
        await review?.removeMarked()
        review?.cleanLinks()
        finishReview()
    }

    /// Cancel in the review, confirmed: everything the import made is deleted and the screen closes.
    func discardImport() async {
        isConfirmingDiscard = false
        // The review is busy with a change: the screen stays up, and the user asks again.
        guard review?.isWorking != true else { return }
        await review?.discardAll()
        close()
    }

    func finishReview(opening: Bool = true) {
        if opening { pendingRuleId = review?.items.first { $0.kind == .rule }?.itemId }
        close()
    }

    /// The screen (the full screen cover, the window) has closed: shows the Rule when the review asked for it.
    func screenDidClose() {
        guard let ruleId = pendingRuleId else { return }
        pendingRuleId = nil
        openRule?(ruleId)
    }

    /// The window was closed by the user, not by the flow: what was saved stays, anything else ends.
    func windowDidClose() {
        switch phase {
        case .idle: break
        case .reviewing:
            // Items marked to be removed stay (only Done deletes them); the links follow what was renamed.
            review?.cleanLinks()
            finishReview(opening: false)
        case .choosing, .preparing, .running, .choosingLists, .editingBlueprint, .failed: close()
        }
        screenDidClose()
    }

    /// The Tables of the list Rules are chosen: the import goes on.
    func continueImport() {
        guard phase == .choosingLists else { return }
        phase = .running
        resumeRun()
    }

    /// The blueprint is as the user wants it: the monsters are added as copies of it.
    func addMonsters() {
        finishBlueprint(addingMonsters: true)
    }

    /// No monsters: the Rules and Tables stay, and the import goes on to the descriptions.
    func skipMonsters() {
        finishBlueprint(addingMonsters: false)
    }

    private func finishBlueprint(addingMonsters: Bool) {
        guard phase == .editingBlueprint else { return }
        addsMonsters = addingMonsters
        phase = .running
        resumeRun()
    }

    /// Lets the run that waits for the user go on; after `run.abandon` it ends there.
    private func resumeRun() {
        pause?.resume()
        pause = nil
    }

    /// The screen closes: whatever is left of the flow is dropped.
    func close() {
        run.abandon()
        resumeRun()
        detection?.cancel()
        detection = nil
        detectionId = UUID()
        pageLoader?.cancel()
        pageLoader = nil
        review = nil
        pages = nil
        phase = .idle
        isConfirmingDiscard = false
        resetRun()
    }

    private func resetRun() {
        isDetectingLanguage = false
        pdfId = nil
        pdfTitle = ""
        stage = .reading(nil)
        notes = []
        listChoice = nil
        blueprintId = nil
        addsMonsters = true
        scanSnapshot = nil
        scanPage = nil
        scanAreas = []
        findings = RulePdfFindings()
        madeItems = []
        describingItemId = nil
        wantedPage = nil
        wantedAreas = []
    }

    // MARK: - Run

    private func perform(pdfId: UUID, runId id: UUID) async throws {
        // Taken only when the run is still the current one: an old run that opens its PDF late must not give the next one
        // its pages.
        let loaded = await steps.pages(pdfId)
        guard run.isCurrent(id) else { return }
        pages = loaded
        let tell: AdventurePdfProgressHandler = { [weak self] progress in
            // A late report of a cancelled run must not show up in the next one.
            guard let self, run.isCurrent(id), isRunning else { return }
            receive(progress)
        }
        var content = try await steps.read(pdfId, language, tell)
        content.reusesExisting = PdfImportSettings.reusesExisting
        content.describesItems = UserDefaults.standard.object(forKey: Self.describesKey) as? Bool ?? true
        content.makesTables = PdfImportSelection.ruleTables.isOn
        content.makesCharacters = PdfImportSelection.ruleCharacters.isOn
        try Task.checkCancellation()
        try Self.requireText(content)
        guard run.isCurrent(id) else { return }
        findings.tables = content.tables.count
        findings.characters = content.creatures.count
        findings.chapters = content.chapters.count

        try await chooseLists(content, runId: id)
        let written = try await write(content, runId: id)
        try Task.checkCancellation()
        guard run.isCurrent(id) else { return }

        stage = .saving
        let reporter = RulePdfSaveReporter(
            made: { [weak self] item in
                guard let self, run.isCurrent(id), isRunning else { return }
                madeItems.append(item)
                show(page: item.page, areas: item.areas.filter { $0.page == item.page })
            },
            describing: { [weak self] completed, total in
                guard let self, run.isCurrent(id), isRunning else { return }
                stage = .describing(completed: completed, total: total)
            },
            describingItem: { [weak self] itemId, page in
                guard let self, run.isCurrent(id), isRunning else { return }
                showDescribed(itemId, page: page)
            }
        )
        var rules = RulePdfSavedRules()
        _ = try await run.save(id) { [content, listChoice] () -> Saved? in
            rules = await steps.save(content, written, listChoice, reporter)
            return self.outcome(content, written, rules.result)
        }
        var addsMonsters = content.makesCharacters && !content.creatures.isEmpty
        // A Cancel during the save ends the run: the blueprint is not asked for then.
        if let blueprintId = rules.blueprintId, addsMonsters, !run.isStopping {
            addsMonsters = try await editBlueprint(blueprintId, runId: id)
        }
        stage = addsMonsters ? .addingMonsters : .saving
        let saved = try await run.save(id) { [content, rules, addsMonsters] () -> Saved? in
            let result = await steps.finish(rules, content, addsMonsters, reporter)
            return self.outcome(content, written, result)
        }
        guard saved != nil else { throw ImportError.notSaved }
        describingItemId = nil
        stage = .completed
        // A moment to see that it is done; a cancel ends it.
        await run.afterSave(id) { try? await Task.sleep(for: steps.completionPause) }
    }

    private func end(_ result: PdfImportRun<Saved>.Result, pdfId: UUID) {
        switch result {
        case .finished(let saved):
            notes = Self.notes(content: saved.content, written: saved.written)
            describingItemId = nil
            stage = .completed
            review = steps.review(
                RulePdfReviewSession(pdfId: pdfId, name: saved.content.name, items: saved.result.items, reuse: saved.result.reuse),
                pages
            )
            phase = .reviewing
        case .failed(let error):
            phase = .failed(error.localizedDescription)
        case .cancelled:
            if isRunning { close() }
        }
    }

    /// Waits for the user to say which Tables become list Rules. Asks nothing for a book without Tables.
    private func chooseLists(_ content: PdfRuleContent, runId id: UUID) async throws {
        guard let choice = steps.listChoice(content), !choice.isEmpty else { return }
        listChoice = choice
        phase = .choosingLists
        try await waitForUser(runId: id)
    }

    /// Waits until the user has changed the blueprint.
    /// - Returns: whether the monsters are to be added.
    private func editBlueprint(_ itemId: UUID, runId id: UUID) async throws -> Bool {
        blueprintId = itemId
        phase = .editingBlueprint
        try await waitForUser(runId: id)
        return addsMonsters
    }

    private func waitForUser(runId id: UUID) async throws {
        await withCheckedContinuation { pause = $0 }
        // Cancelled while the screen waited.
        try Task.checkCancellation()
        guard run.isCurrent(id) else { throw CancellationError() }
    }

    /// The steps of every chapter. A chapter the model cannot write is kept as it is written in the book.
    private func write(_ content: PdfRuleContent, runId id: UUID) async throws -> [RulePdfWrittenChapter] {
        let tables = Self.tableNames(of: content.tables)
        var written: [RulePdfWrittenChapter] = []
        for (done, chapter) in content.chapters.enumerated() {
            guard run.isCurrent(id) else { break }
            stage = .writing(completed: done, total: content.chapters.count)
            show(page: chapter.firstPage, areas: RulePdfAreas.areas(ofParagraphs: Array(chapter.paragraphs.indices), in: chapter)
                .filter { $0.page == chapter.firstPage })
            do {
                let draft = try await steps.write(chapter, tables, content.language, stepModel)
                written.append(RulePdfWrittenChapter(chapter: chapter, steps: draft.steps, plainReason: draft.isPartlyPlain ? .failed : nil))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                let reason: RulePdfPlainReason = switch error as? RulePdfStepError {
                case .unavailable: .unavailable
                case .quotaReached: .quotaReached
                default: .failed
                }
                written.append(RulePdfWrittenChapter(
                    chapter: chapter, steps: RulePdfStepWriter.plainSteps(chapter, tables: tables), plainReason: reason
                ))
            }
        }
        return written
    }

    /// The tables of the book in the order they are saved: dice tables first, then lists.
    static func tableNames(of content: PdfTableContent) -> [RulePdfTableName] {
        content.tables.map { RulePdfTableName(name: $0.name, page: $0.page) }
            + content.lists.map { RulePdfTableName(name: $0.name, page: $0.page) }
    }

    private static func notes(content: PdfRuleContent, written: [RulePdfWrittenChapter]) -> [RulePdfImportNote] {
        var notes: [RulePdfImportNote] = []
        for kind in RulePdfChapterKind.allCases where !content.chapters.contains(where: { $0.kind == kind }) {
            notes.append(.missingChapter(kind))
        }
        for reason in written.compactMap(\.plainReason) where !notes.contains(.plainText(reason)) {
            notes.append(.plainText(reason))
        }
        notes += content.chapters.filter(\.isCut).map { .cutChapter($0.kind) }
        if !content.text.report.blockingIssues.isEmpty { notes.append(.textWarnings) }
        return notes
    }

    private func receive(_ progress: AdventurePdfProgress) {
        stage = .reading(progress)
        if progress.step == .readingText { findings.pages = max(findings.pages, progress.total) }
        if let page = progress.page { show(page: page) }
        if case .words(let count) = progress.highlight { findings.words += count }
    }

    // MARK: - Pages

    /// Shows what is described now: its row, and its page with its places. A portrait is described for its Character.
    private func showDescribed(_ itemId: UUID, page: Int?) {
        let item = madeItems.first { $0.itemId == itemId || $0.photoId == itemId }
        describingItemId = item?.id
        guard let page = page ?? item?.page else { return }
        show(page: page, areas: item?.areas.filter { $0.page == page } ?? [])
    }

    /// Shows `page`. While a page is rendered only the newest wish is kept.
    private func show(page: Int, areas: [PdfPageArea] = []) {
        wantedPage = page
        wantedAreas = areas
        guard pageLoader == nil else { return }
        let id = run.runId
        pageLoader = Task { [weak self] in
            await self?.loadWantedPages(run: id)
        }
    }

    private func loadWantedPages(run id: UUID) async {
        while let page = wantedPage, !Task.isCancelled {
            let areas = wantedAreas
            wantedPage = nil
            if page == scanPage, scanSnapshot != nil {
                scanAreas = areas
                continue
            }
            guard let pages else { break }
            let snapshot = await pages.snapshot(pageNumber: page, longSide: PdfPageSnapshot.runLongSide)
            // The loader of a run that was replaced leaves the screen and the loader of the next one alone.
            guard run.isCurrent(id) else { return }
            // Shown even when another page is wanted by now: a fast step would never show one otherwise.
            if let snapshot, phase == .running {
                scanSnapshot = snapshot
                scanPage = page
                scanAreas = areas
            }
        }
        pageLoader = nil
    }

    /// The book must have text, and something to make of it.
    private static func requireText(_ content: PdfRuleContent) throws {
        guard !content.text.sections.isEmpty else { throw ImportError.nothingRead }
        let issues = content.text.report.blockingIssues
        if issues.contains(.noTextLayer) { throw ImportError.scan }
        if issues.contains(.garbledEncoding) { throw ImportError.garbled }
        if content.chapters.isEmpty, content.tables.isEmpty, content.creatures.isEmpty { throw ImportError.noRules }
        // A book of stat blocks only: without "Make Monsters & NPCs" the run would save nothing.
        if content.chapters.isEmpty, content.tables.isEmpty, !content.makesCharacters { throw ImportError.monstersOff }
    }

    enum ImportError: LocalizedError {
        case nothingRead
        case scan
        case garbled
        case noRules
        case monstersOff
        case notSaved

        var errorDescription: String? {
            switch self {
            case .nothingRead:
                String(localized: "No text was found in the PDF.", bundle: .module)
            case .scan:
                String(localized: "The PDF has no text, it is probably a scan. Reading scans is not supported yet.", bundle: .module)
            case .garbled:
                String(localized: "The text of the PDF cannot be read: its characters are not stored as text.", bundle: .module)
            case .noRules:
                String(localized: "No rules for characters, no tables and no stat blocks were found in the PDF.", bundle: .module)
            case .monstersOff:
                String(localized: "Only stat blocks were found in the PDF. Turn on “Make Monsters & NPCs” to import them.", bundle: .module)
            case .notSaved:
                String(localized: "The rules could not be saved.", bundle: .module)
            }
        }
    }
}

#endif
