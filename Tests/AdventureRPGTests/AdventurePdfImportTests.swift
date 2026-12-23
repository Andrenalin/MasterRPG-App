// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
@testable import CoreRPG
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import AdventureRPG
@testable import GeneratorRPG
import MapRPG
import PDFKit
import PdfRPG
import RPGResourcesDebug
import PhotoRPG
import TableRPG
@testable import CharacterRPG

/// "New Adventure from PDF": the model's choices and errors, and the Adventure that is saved.
@MainActor
@Suite("Adventure PDF import")
struct AdventurePdfImportTests {
    final class Recorder {
        var saved = 0
        var readCalls = 0
        var savedContent: PdfAdventureContent?
        /// What the read step reports before it ends.
        var readProgress: [AdventurePdfProgress] = []
        /// The items the save step says it made.
        var madeItems: [AdventureReviewItem] = []
        /// The save step waits while this is set.
        var holdSave = false
        /// The language the language step finds in the PDF.
        var detectedLanguage = OutputLanguage.supported[1]
        /// The language the read step was asked to describe the items in.
        var readLanguage: OutputLanguage?
    }

    struct Failure: LocalizedError {
        var errorDescription: String? { "boom" }
    }

    static func section(_ title: String, _ content: String, page: Int = 1) -> AdventureTextSection {
        AdventureTextSection(title: title, content: content, firstPage: page, lastPage: page)
    }

    static func report(issues: Set<AdventureTextIssue> = []) -> AdventureTextReport {
        AdventureTextReport(
            pages: [],
            issues: issues,
            language: "de",
            languageConfidence: 1,
            removedRunningLines: [],
            continuedParagraphs: 0,
            pictureTitleCount: 0
        )
    }

    static func content(
        name: String = "Der Turm",
        sections: [AdventureTextSection] = [section("Einleitung", "Es war einmal.")],
        issues: Set<AdventureTextIssue> = []
    ) -> PdfAdventureContent {
        PdfAdventureContent(name: name, text: AdventureText(sections: sections, report: report(issues: issues)))
    }

    static func steps(
        recorder: Recorder,
        content: PdfAdventureContent = content(),
        readError: (any Error)? = nil,
        wait: Bool = false
    ) -> AdventurePdfImportSteps {
        AdventurePdfImportSteps(
            read: { _, language, progress in
                recorder.readCalls += 1
                recorder.readLanguage = language
                for report in recorder.readProgress { progress(report) }
                if wait { try await Task.sleep(for: .seconds(30)) }
                if let readError { throw readError }
                return content
            },
            language: { _ in recorder.detectedLanguage },
            save: { saved, progress in
                recorder.saved += 1
                recorder.savedContent = saved
                progress(AdventurePdfProgress(step: .savingPictures, completed: 0, total: saved.pictures.count))
                for item in recorder.madeItems { progress.made(item) }
                // A cancelled task's sleep ends at once, so this yields instead.
                while recorder.holdSave { await Task.yield() }
                return AdventurePdfImportResult(adventureId: UUID())
            },
            name: { _ in "Der Turm" },
            title: { _ in "Der Turm (PDF)" },
            completionPause: .zero
        )
    }

    static func finish(_ model: AdventurePdfImportModel) async throws {
        try #require(await awaitCondition { !model.isRunning })
    }

    // MARK: - Model

    @Test("The PDF is chosen in the flow, the import starts, and the review follows")
    func choices() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))

        // A choice before the flow asks for it is ignored.
        model.choosePdf(UUID())
        #expect(!model.isRunning)
        #expect(!model.isActive)

        model.begin()
        #expect(model.isChoosing)
        #expect(model.isActive)
        model.choosePdf(UUID())
        #expect(!model.isChoosing)
        // The language is asked for before the PDF is read.
        #expect(model.isPreparing)
        #expect(!model.isRunning)
        #expect(model.pdfTitle == "Der Turm (PDF)")
        model.start()
        #expect(model.isPreparing)
        #expect(recorder.readCalls == 0)
        try #require(await awaitCondition { !model.isDetectingLanguage })
        model.start()
        #expect(model.isRunning)
        try await Self.finish(model)

        guard case .reviewing(_, let name, let hasWarnings) = model.phase else {
            Issue.record("expected reviewing, got \(model.phase)")
            return
        }
        #expect(name == "Der Turm")
        #expect(!hasWarnings)
        #expect(recorder.saved == 1)
        #expect(recorder.savedContent?.text.sections.map(\.title) == ["Einleitung"])
        // The review is part of the run: the flow stays up until it is finished.
        #expect(model.isActive)
        #expect(model.result?.name == "Der Turm")
        model.finishReview(opening: false)
        #expect(model.phase == .idle)
    }

    @Test("The banner of the cover, the lines of its lettering put together, names no entry; a title of two parts or of another page does")
    func coverBannerIsNoName() {
        let banner = Self.section("EIN 4-SEITER DUNGEON – DER TURM DES – EIN DS-ABENTEUER VON AGONIRA", "Der Turm ist dazu gedacht.")
        let pageName = AdventureRootModel.entryName(of: Self.section("", "Text"))
        #expect(AdventureRootModel.entryName(of: banner, coverPage: 1) == pageName)
        // Not on the cover page, or no coverPage known: the title is the name.
        let later = Self.section("A – B – C", "Text", page: 3)
        #expect(AdventureRootModel.entryName(of: later, coverPage: 1) == AdventureTitleCase.normalized("A – B – C"))
        #expect(AdventureRootModel.entryName(of: banner) != pageName)
        // A title of two parts on the cover is a name ("Der Turm – Eingang").
        let two = Self.section("Der Turm – Eingang", "Text")
        #expect(AdventureRootModel.entryName(of: two, coverPage: 1) == AdventureTitleCase.normalized("Der Turm – Eingang"))
    }

    @Test("The language of the PDF is offered, and the one the user picks is what the PDF is read with")
    func chosenLanguage() async throws {
        let recorder = Recorder()
        recorder.detectedLanguage = OutputLanguage.supported[1]
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        model.begin()
        model.choosePdf(UUID())
        try #require(await awaitCondition { !model.isDetectingLanguage })
        #expect(model.language == OutputLanguage.supported[1])

        // The detection was wrong: the user picks English.
        model.language = OutputLanguage.supported[0]
        model.start()
        try await Self.finish(model)
        #expect(recorder.readLanguage == OutputLanguage.supported[0])
        model.finishReview(opening: false)
    }

    @Test("The reference Character chosen before the start is what the stat blocks are saved with, and the review keeps it")
    func chosenTemplate() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        let first = UUID()
        let second = UUID()
        model.begin()
        model.choosePdf(UUID())
        try #require(await awaitCondition { !model.isDetectingLanguage })
        model.chooseTemplate(first)
        // The user changes their mind, then takes the choice back and chooses again.
        model.chooseTemplate(nil)
        model.chooseTemplate(second)

        model.start()
        try await Self.finish(model)
        #expect(recorder.savedContent?.templateId == second)
        #expect(model.result?.templateId == second)
        model.finishReview(opening: false)

        // A new flow starts without the choice of the last one.
        model.begin()
        #expect(model.templateId == nil)
        model.cancel()
    }

    @Test("Cancel in the language step ends the flow without reading the PDF")
    func cancelLanguageStep() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        model.begin()
        model.choosePdf(UUID())
        try #require(await awaitCondition { !model.isDetectingLanguage })
        model.cancel()
        #expect(model.phase == .idle)
        #expect(recorder.readCalls == 0)
    }

    @Test("Done in the review shows the new Adventure once the screen has closed")
    func doneOpensAdventure() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        var opened: [UUID] = []
        model.openAdventure = { opened.append($0) }
        model.start(pdfId: UUID())
        try await Self.finish(model)
        guard case .reviewing(let adventureId, _, _) = model.phase else {
            Issue.record("expected reviewing, got \(model.phase)")
            return
        }

        model.finishReview()
        #expect(model.phase == .idle)
        // Not before the cover or window has closed.
        #expect(opened.isEmpty)
        model.screenDidClose()
        #expect(opened == [adventureId])
        model.screenDidClose()
        #expect(opened == [adventureId])
    }

    @Test("Closing the window of a review keeps the review's edits and opens nothing")
    func windowClosedInReview() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        var opened: [UUID] = []
        model.openAdventure = { opened.append($0) }
        model.start(pdfId: UUID())
        try await Self.finish(model)

        model.windowDidClose()
        #expect(model.phase == .idle)
        #expect(opened.isEmpty)
    }

    @Test("Closing the window while the PDF is read cancels the import")
    func windowClosedWhileRunning() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, wait: true))
        model.start(pdfId: UUID())
        try #require(await awaitCondition { recorder.readCalls == 1 })

        model.windowDidClose()

        #expect(model.phase == .idle)
        try await Task.sleep(for: .milliseconds(100))
        #expect(recorder.saved == 0)
    }

    @Test("The screen follows the page, the numbers, the pictures taken and each item that is saved")
    func liveData() async throws {
        let recorder = Recorder()
        recorder.readProgress = [
            AdventurePdfProgress(step: .readingText, completed: 1, total: 4, page: 1, highlight: .words(120)),
            AdventurePdfProgress(step: .readingText, completed: 2, total: 4, page: 2, highlight: .words(80)),
            AdventurePdfProgress(step: .readingImageText, completed: 2, total: 4, page: 2, highlight: .recognized("Die Gruft")),
            AdventurePdfProgress(step: .findingPictures, completed: 2, total: 4, page: 2, highlight: .pictures(3))
        ]
        recorder.madeItems = [
            AdventureReviewItem(kind: .photo, name: "Gruft", page: 2),
            AdventureReviewItem(kind: .map, name: "Erdgeschoss", page: 3)
        ]
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        model.start(pdfId: UUID())
        try await Self.finish(model)

        // The numbers stay for the transition to the review. The count of pictures is the one of the finished reading, not
        // the sum of the pages (which counts logos).
        #expect(model.findings.words == 200)
        #expect(model.findings.pictures == 0)
        #expect(model.findings.sections == 1)
        #expect(model.findings.pages == 4)
        #expect(model.madeItems.map(\.name) == ["Gruft", "Erdgeschoss"])
        #expect(model.isCompleted)
        #expect(model.fractionCompleted == 1)
        #expect(model.recognizedText?.text == "Die Gruft")
        model.close()
        #expect(model.findings == AdventurePdfFindings())
        #expect(model.madeItems.isEmpty)
    }

    @Test("A cancel after the saving has begun goes on to the review")
    func cancelWhileSaving() async throws {
        let recorder = Recorder()
        recorder.holdSave = true
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        model.start(pdfId: UUID())
        try #require(await awaitCondition { recorder.saved == 1 })

        model.cancel()
        // Items exist: the flow does not vanish, the review comes.
        #expect(model.isRunning)
        recorder.holdSave = false
        try await Self.finish(model)

        guard case .reviewing = model.phase else {
            Issue.record("expected reviewing, got \(model.phase)")
            return
        }
    }

    @Test("Cancel is there in every part; in the review it asks before it discards the import")
    func cancelInTheReviewAsks() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        #expect(!model.canCancel)
        model.begin()
        #expect(model.canCancel)
        model.choosePdf(UUID())
        #expect(model.canCancel)
        try #require(await awaitCondition { !model.isDetectingLanguage })
        model.start()
        #expect(model.canCancel)
        try await Self.finish(model)
        #expect(model.isReviewing)
        #expect(model.canCancel)

        // Cancel only asks; the review stays until the discard is confirmed.
        model.cancel()
        #expect(model.isReviewing)
        #expect(model.isConfirmingDiscard)
        await model.discardImport()
        #expect(model.phase == .idle)
        #expect(!model.isConfirmingDiscard)
    }

    @Test("The progress bar follows what the steps report, page by page")
    func progressWhileReading() async throws {
        let recorder = Recorder()
        recorder.readProgress = [
            AdventurePdfProgress(step: .readingText, completed: 3, total: 12),
            AdventurePdfProgress(step: .readingImageText, completed: 6, total: 12)
        ]
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, wait: true))
        // Before the first report: the run has started, nothing is known yet.
        #expect(model.fractionCompleted == 0)
        model.start(pdfId: UUID())
        try #require(await awaitCondition { model.progress?.step == .readingImageText })

        #expect(model.progress?.completed == 6)
        #expect(!model.stepTitle.isEmpty)
        #expect(model.detail?.contains("6") == true && model.detail?.contains("12") == true)
        let expected = AdventurePdfProgress.Step.readingText.weight + AdventurePdfProgress.Step.readingImageText.weight / 2
        #expect(abs(model.fractionCompleted - expected) < 0.0001)

        model.cancel()
    }

    @Test("The saving step is told per picture; without pictures the adventure itself is saved")
    func progressWhileSaving() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        model.start(pdfId: UUID())
        try await Self.finish(model)
        #expect(model.progress?.step == .savingPictures)
        #expect(model.progress?.total == 0)
        #expect(model.detail == nil)
    }

    @Test("Cancelling the choice starts nothing")
    func cancelChoosing() {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))
        model.begin()
        model.cancel()
        #expect(!model.isChoosing)
        #expect(!model.isActive)
        #expect(!model.isRunning)
        // A late choice of the closed flow starts nothing.
        model.choosePdf(UUID())
        #expect(!model.isRunning)
        #expect(recorder.readCalls == 0)
    }

    @Test("Cancel while reading saves nothing")
    func cancelWhileRunning() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, wait: true))
        model.start(pdfId: UUID())
        try #require(await awaitCondition { recorder.readCalls == 1 })

        model.cancel()

        #expect(model.phase == .idle)
        // Give a late save the chance to happen.
        try await Task.sleep(for: .milliseconds(100))
        #expect(recorder.saved == 0)
        #expect(model.phase == .idle)
    }

    @Test("A second start while running is ignored")
    func oneAtATime() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, wait: true))
        model.start(pdfId: UUID())
        model.start(pdfId: UUID())
        model.begin()
        #expect(!model.isChoosing)
        try #require(await awaitCondition { recorder.readCalls >= 1 })
        #expect(recorder.readCalls == 1)
        model.cancel()
    }

    @Test("A read error is shown and nothing is saved")
    func readError() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, readError: Failure()))
        model.start(pdfId: UUID())
        try await Self.finish(model)
        #expect(model.phase == .failed("boom"))
        #expect(recorder.saved == 0)

        // Cancel closes the failure.
        model.cancel()
        #expect(model.phase == .idle)
    }

    @Test("A PDF without sections, a scan and a broken font encoding are told apart and save nothing")
    func unusableText() async throws {
        let cases: [(PdfAdventureContent, AdventurePdfImportModel.ImportError)] = [
            (Self.content(sections: []), .nothingRead),
            (Self.content(issues: [.noTextLayer]), .scan),
            (Self.content(issues: [.garbledEncoding]), .garbled),
        ]
        for (content, expected) in cases {
            let recorder = Recorder()
            let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, content: content))
            model.start(pdfId: UUID())
            try await Self.finish(model)
            #expect(model.phase == .failed(expected.localizedDescription))
            #expect(recorder.saved == 0)
        }
    }

    @Test("Text that may be incomplete is saved and the review says so")
    func warnings() async throws {
        for issue in [AdventureTextIssue.lostText, .brokenFlow] {
            let recorder = Recorder()
            let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, content: Self.content(issues: [issue])))
            model.start(pdfId: UUID())
            try await Self.finish(model)
            guard case .reviewing(_, _, let hasWarnings) = model.phase else {
                Issue.record("expected reviewing for \(issue), got \(model.phase)")
                continue
            }
            #expect(hasWarnings)
            #expect(recorder.saved == 1)
        }
        // Hints that do not make the text unusable are no warning.
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, content: Self.content(issues: [.pictureTitles, .orderDiffersFromPdf])))
        model.start(pdfId: UUID())
        try await Self.finish(model)
        guard case .reviewing(_, _, let hasWarnings) = model.phase else {
            Issue.record("expected reviewing, got \(model.phase)")
            return
        }
        #expect(!hasWarnings)
    }

    // MARK: - Save

    @Test("Each section is an entry: title is the name, text the content; a section without title is named after its page")
    func saveEntries() async throws {
        let root = try await MockRoot.importTestData()
        let content = Self.content(name: "  Der Turm \n", sections: [
            Self.section("", "Vor dem ersten Titel.", page: 2),
            Self.section("Die Halle", "Eine große Halle."),
            Self.section("  Der Keller ", "Dunkel."),
        ])

        let id = await root.importAdventure(content).adventureId

        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        #expect(saved.name == "Der Turm")
        // The first section has no title: it is named after its page, never left blank.
        #expect(saved.entries.first?.name.contains("2") == true)
        #expect(saved.entries.dropFirst().map(\.name) == ["Die Halle", "Der Keller"])
        #expect(saved.entries.map(\.content) == ["Vor dem ersten Titel.", "Eine große Halle.", "Dunkel."])
        #expect(Set(saved.entries.map(\.id)).count == 3)
    }

    @Test("Titles and picture names printed in capitals are written like names; abbreviations stay")
    func saveTitleCase() async throws {
        let root = try await MockRoot.importTestData()
        let data = try Self.jpegData()
        let content = PdfAdventureContent(
            name: "Der Turm",
            text: AdventureText(
                sections: [Self.section("DER TURM VON BARCAMAR", "Text."), Self.section("WERTE FÜR KÖR", "Text.")],
                report: Self.report()
            ),
            pictures: [Self.picture("Der Turm – GROSSE HALLE", section: 0, use: .adventure, data: data)]
        )

        let id = await root.importAdventure(content).adventureId

        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        #expect(saved.entries.map(\.name) == ["Der Turm von Barcamar", "Werte für KÖR"])
        #expect(saved.entries[0].content.contains("[Der Turm – Grosse Halle]"))
    }

    static func jpegData() throws -> Data {
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    static func picture(_ name: String, section: Int?, use: AdventurePictureUse, data: Data) -> AdventurePicture {
        AdventurePicture(page: 1, name: name, caption: nil, sectionIndex: section, use: use, pixelWidth: 64, pixelHeight: 64, data: data)
    }

    @Test("Every picture becomes a photo; only the pictures of the story are linked, at the end of their entry")
    func savePictures() async throws {
        let root = try await MockRoot.importTestData()
        let data = try Self.jpegData()
        let sections = [Self.section("Die Halle", "Eine große Halle."), Self.section("Der Keller", "Dunkel.")]
        let content = PdfAdventureContent(
            name: "Der Turm",
            text: AdventureText(sections: sections, report: Self.report()),
            pictures: [
                Self.picture("Der Turm – Halle", section: 0, use: .adventure, data: data),
                Self.picture("Der Turm – Halle 2", section: 0, use: .adventure, data: data),
                Self.picture("Der Turm – Wolf", section: 1, use: .character(segment: 0), data: data),
                Self.picture("Der Turm – Keller", section: 1, use: .map(map: 0), data: data)
            ]
        )

        let id = await root.importAdventure(content).adventureId

        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        let photos = root.photoRoot.itemControllable
        let allPhotos = photos.itemDataModel.items.compactMap { photos.itemSync(for: $0) }
        let photoItems = ["Der Turm – Halle", "Der Turm – Halle 2", "Der Turm – Wolf", "Der Turm – Keller"].map { name in
            allPhotos.first { $0.name == name }
        }
        let photoIds = try photoItems.map { try #require($0).id }
        #expect(photoItems.allSatisfy { $0?.fileUrl != nil })

        let hall = LinkBuilder.markdown(name: "Der Turm – Halle", module: .photo, itemId: photoIds[0])
        let hall2 = LinkBuilder.markdown(name: "Der Turm – Halle 2", module: .photo, itemId: photoIds[1])
        #expect(saved.entries[0].content == "Eine große Halle.\n\n\(hall) · \(hall2)")
        // The creature and the map are photos, but the Adventure does not link them.
        #expect(saved.entries[1].content == "Dunkel.")
        // All of them are in one Photo folder named like the PDF.
        let folderId = try #require(photoItems[0]?.parentId)
        #expect(photoItems.allSatisfy { $0?.parentId == folderId })
        let folder = try #require(photos.itemSync(for: folderId))
        #expect(folder.name == "Der Turm")
        #expect(folder.category == .folder)
    }

    @Test("The tables the table reader found become Tables, and the entry of their section links to them")
    func saveTables() async throws {
        let root = try await MockRoot.importTestData()
        let sections = [
            Self.section("Die Halle", "Eine große Halle.", page: 3),
            Self.section("Zufallsbegegnungen", "1-10: Wölfe\n\n11-20: Bären", page: 4),
        ]
        let table = PdfExtractedTable(
            name: "Zufallsbegegnungen am Turm", detail: "", die: "W20",
            rows: [PdfTableRow(key: "1-10", content: "Wölfe", rolls: 1...10), PdfTableRow(key: "11-20", content: "Bären", rolls: 11...20)],
            page: 4, issues: []
        )
        let list = PdfExtractedList(name: "Hellebardenliste", entries: [PdfListEntry(name: "Axt", content: "6GM"), PdfListEntry(name: "Dolch", content: "2GM")], page: 3)
        let content = PdfAdventureContent(
            name: "Der Turm",
            text: AdventureText(sections: sections, report: Self.report()),
            tables: PdfTableContent(name: "Der Turm", tables: [table], lists: [list])
        )

        let id = await root.importAdventure(content).adventureId

        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        let tableController = root.tableRoot.itemControllable
        let tables = tableController.itemDataModel.items.compactMap { tableController.itemSync(for: $0) as? TableModel }.filter { $0.category != .folder }
        let encounters = try #require(tables.first { $0.name == "Zufallsbegegnungen am Turm" })
        let weapons = try #require(tables.first { $0.name == "Hellebardenliste" })
        #expect(encounters.tableType == .dice)
        #expect(encounters.entries.map(\.name) == ["1-10", "11-20"])
        #expect(weapons.tableType == .list)
        // The rows are on the Table, not in the Adventure: its section is one entry named like the Table whose content is the
        // link. The list is no text of its page (the section stays as it is), so it has an entry after that section.
        let encountersLink = LinkBuilder.markdown(name: "Zufallsbegegnungen am Turm", module: .table, itemId: encounters.id)
        let weaponsLink = LinkBuilder.markdown(name: "Hellebardenliste", module: .table, itemId: weapons.id)
        #expect(saved.entries.map(\.name) == ["Die Halle", "Hellebardenliste", "Zufallsbegegnungen am Turm"])
        #expect(saved.entries.map(\.content) == ["Eine große Halle.", weaponsLink, encountersLink])
    }

    static let wolfStats = "KÖR: 5 AGI: 7 GEI: 2 ST: 1 BE: 0 VE: 6\n\nBewaffnung Panzerung Biss (WB+1) Fell (PA+1)\n\nTalente: Witterung I\n\nBeute: BW: 1A:5 GH: 6 GK: no EP: 78"

    @Test("A stat block becomes a Character with its values, its picture is the portrait, and the entry of its section links to it")
    func saveCharacters() async throws {
        let root = try await MockRoot.importTestData()
        // The first paragraph is the story, then the stat block.
        let text = AdventureText(sections: [Self.section("Der Wolf", "Ein grauer Wolf lauert.\n\n" + Self.wolfStats, page: 7)], report: Self.report())
        let classification = text.classified()
        let segment = try #require(classification.segments.firstIndex { $0.kind == .character })
        let content = PdfAdventureContent(
            name: "Der Turm",
            text: text,
            pictures: [Self.picture("Der Turm – Wolf", section: 0, use: .character(segment: segment), data: try Self.jpegData())]
        )
        let photosBefore = root.photoRoot.itemControllable.itemDataModel.items.count

        let id = await root.importAdventure(content).adventureId

        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        let controller = root.characterRoot.itemControllable
        let characters = controller.itemDataModel.items.compactMap { controller.itemSync(for: $0) as? ValueModel }
        let wolf = try #require(characters.first { $0.name == "Der Wolf" })
        let entries = Dictionary(uniqueKeysWithValues: wolf.entries.map { ($0.name, $0.value) })
        #expect(entries["KÖR"] == "5")
        #expect(entries["ST"] == "1")
        #expect(entries["EP"] == "78")
        #expect(entries["Talente"] == "Witterung I")
        #expect(entries["Beute"] == "BW: 1A:5")
        // The picture is the portrait of the Character; it makes one Photo, not two.
        #expect(wolf.photoId != nil)
        #expect(root.photoRoot.itemControllable.itemDataModel.items.count == photosBefore + 1)
        // The stat block is on the Character: the story stays, and an entry named like the Character holds only the link.
        let link = LinkBuilder.markdown(name: "Der Wolf", module: .value, itemId: wolf.id)
        #expect(saved.entries.map(\.name) == ["Der Wolf", "Der Wolf"])
        #expect(saved.entries.map(\.content) == ["Ein grauer Wolf lauert.", link])
    }

    @Test("A level with a picture and numbered rooms becomes a Map: the picture is its background, not a Photo of the Adventure, and the entry links to it")
    func saveMaps() async throws {
        let root = try await MockRoot.importTestData()
        let data = try Self.jpegData()
        let text = AdventureText(
            sections: [
                Self.section("ERDGESCHOSS", "Feucht und kalt.", page: 3),
                Self.section("1. Eingangshalle", "Eine hohe Halle.", page: 3),
                Self.section("2. Wachraum", "Zwei Wachen.", page: 4),
                Self.section("3. Küche", "Altes Fett.", page: 4),
            ],
            report: Self.report()
        )
        let classification = text.classified()
        let pictures = [
            Self.picture("Turm – Erdgeschoss", section: 1, use: .map(map: 0), data: data),
            Self.picture("Turm – Wappen", section: 0, use: .adventure, data: data),
        ]
        let maps = AdventureMapReader.maps(in: text, classification: classification, pictures: pictures)
        #expect(maps.count == 1)
        let content = PdfAdventureContent(name: "Turm", text: text, pictures: pictures, maps: PdfMapContent(name: "Turm", maps: maps))
        let photosBefore = root.photoRoot.itemControllable.itemDataModel.items.count
        let mapsBefore = Set(root.mapRoot.itemControllable.itemDataModel.items)

        let id = await root.importAdventure(content).adventureId

        let controller = root.mapRoot.itemControllable
        let created = controller.itemDataModel.items.filter { !mapsBefore.contains($0) }
        #expect(created.count == 1)
        let mapId = try #require(created.first)
        let map = try #require(controller.itemSync(for: mapId) as? MapModel)
        #expect(map.name == "Turm – Erdgeschoss")
        let roomNames = map.entries.filter { !$0.isHexGrid }.map { $0.name }
        #expect(roomNames == ["1. Eingangshalle", "2. Wachraum", "3. Küche"])
        // The Map's photo and the picture of the story: two Photos, the picture of the level is not saved twice. With the
        // Photo folder named like the PDF that holds them both, three new items.
        let photos = root.photoRoot.itemControllable
        #expect(photos.itemDataModel.items.count == photosBefore + 3)
        let mapPhotoId = try #require(map.photoId)
        let photoFolderId = try #require(photos.itemSync(for: mapPhotoId)?.parentId)
        #expect(photos.itemSync(for: photoFolderId)?.name == "Turm")
        #expect(photos.itemSync(for: photoFolderId)?.category == .folder)
        let storyPhotos = photos.itemDataModel.items.compactMap { photos.itemSync(for: $0) }.filter { $0.name == "Turm – Wappen" }
        #expect(storyPhotos.count == 1)
        #expect(storyPhotos.first?.parentId == photoFolderId)
        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        // The rooms are on the Map: the level and its rooms are one entry named like the Map, with the link to the Map (and
        // the link to the picture of the level's story, which has no entry of its own any more).
        let link = LinkBuilder.markdown(name: map.name, module: .map, itemId: map.id)
        let storyPhotoLink = LinkBuilder.markdown(name: "Turm – Wappen", module: .photo, itemId: try #require(storyPhotos.first).id)
        #expect(saved.entries.map(\.name) == ["Turm – Erdgeschoss"])
        #expect(saved.entries.map(\.content) == ["\(link) · \(storyPhotoLink)"])
    }

    // MARK: - Entries of imported parts

    /// A text and its classification for the planner tests: the sections as given, each with its paragraphs.
    static func planned(_ sections: [(String, String)], pieces: [AdventurePdfPiece], pictureLinks: [Int: [String]] = [:]) -> [AdventureEntryModel] {
        let text = AdventureText(sections: sections.map { Self.section($0.0, $0.1) }, report: Self.report())
        return AdventureRootModel.importedEntries(text: text, classification: text.classified(), pictureLinks: pictureLinks, pieces: pieces)
    }

    @Test("All sections of a level are one entry named like the Map; what its rooms hold is linked from it")
    func levelIsOneEntry() {
        let sections = [
            ("Einleitung", "Der Turm ist alt."),
            ("ERDGESCHOSS", "Feucht und kalt."),
            ("1. Eingangshalle", "Eine hohe Halle."),
            ("2. Wachraum", "Zwei Wachen."),
            ("Der Hof", "Ein Brunnen."),
        ]
        let piece = AdventurePdfPiece(kind: .map, name: "Turm – Erdgeschoss", link: "[map]", sectionIndex: 1, removedSections: [1, 2, 3])
        let entries = Self.planned(sections, pieces: [piece], pictureLinks: [2: ["[bild]"]])

        #expect(entries.map(\.name) == ["Einleitung", "Turm – Erdgeschoss", "Der Hof"])
        #expect(entries.map(\.content) == ["Der Turm ist alt.", "[map] · [bild]", "Ein Brunnen."])
    }

    @Test("A Map or Table that the entry before mentions is linked from that entry and has none of its own")
    func mentionedInTheBlockBefore() {
        let keller = ("Der Keller", "Die Karte Erdgeschoss zeigt den Weg.")
        let mentioned = Self.planned(
            [keller, ("ERDGESCHOSS", "Feucht.")],
            pieces: [AdventurePdfPiece(kind: .map, name: "Turm – Erdgeschoss", link: "[map]", sectionIndex: 1, removedSections: [1])]
        )
        #expect(mentioned.map(\.name) == ["Der Keller"])
        #expect(mentioned.map(\.content) == ["Die Karte Erdgeschoss zeigt den Weg.\n\n[map]"])

        // Not mentioned: an entry of its own, named like the Table or the Map.
        let unmentioned = Self.planned(
            [keller, ("Der Hof", "Ein Brunnen."), ("DACHBODEN", "Staub.")],
            pieces: [
                AdventurePdfPiece(kind: .table, name: "Zufallsbegegnungen", link: "[tabelle]", sectionIndex: 1),
                AdventurePdfPiece(kind: .map, name: "Turm – Dachboden", link: "[map]", sectionIndex: 2, removedSections: [2]),
            ]
        )
        #expect(unmentioned.map(\.name) == ["Der Keller", "Der Hof", "Zufallsbegegnungen", "Turm – Dachboden"])
        #expect(unmentioned.map(\.content) == ["Die Karte Erdgeschoss zeigt den Weg.", "Ein Brunnen.", "[tabelle]", "[map]"])
    }

    @Test("A stat block is left out of its section and has an entry of its own, even when the story before it mentions it")
    func characterIsAlwaysItsOwnEntry() throws {
        let text = AdventureText(sections: [Self.section("Der Wolf", "Ein Wolf lauert.\n\n" + Self.wolfStats)], report: Self.report())
        let classification = text.classified()
        let segment = try #require(classification.segments.firstIndex { $0.kind == .character })
        let piece = AdventurePdfPiece(kind: .character, name: "Wolf", link: "[wolf]", sectionIndex: 0, removedSegments: [segment])

        let entries = AdventureRootModel.importedEntries(text: text, classification: classification, pictureLinks: [0: ["[bild]"]], pieces: [piece])

        #expect(entries.map(\.name) == ["Der Wolf", "Wolf"])
        #expect(entries.map(\.content) == ["Ein Wolf lauert.\n\n[bild]", "[wolf]"])
    }

    @Test("A section that is only a stat block is the entry of the Character; its picture link goes there")
    func sectionOfOnlyAStatBlock() throws {
        let text = AdventureText(sections: [Self.section("Der Wolf", Self.wolfStats)], report: Self.report())
        let classification = text.classified()
        let segment = try #require(classification.segments.firstIndex { $0.kind == .character })
        let piece = AdventurePdfPiece(kind: .character, name: "Wolf", link: "[wolf]", sectionIndex: 0, removedSegments: [segment])

        let entries = AdventureRootModel.importedEntries(text: text, classification: classification, pictureLinks: [0: ["[bild]"]], pieces: [piece])

        #expect(entries.map(\.name) == ["Wolf"])
        #expect(entries.map(\.content) == ["[wolf] · [bild]"])
    }

    @Test("A creature or table inside the rooms of a level is linked from the entry of the level")
    func piecesInsideALevel() throws {
        let text = AdventureText(sections: [
            Self.section("ERDGESCHOSS", "Feucht."),
            Self.section("1. Eingangshalle", "Eine Halle.\n\n" + Self.wolfStats),
        ], report: Self.report())
        let classification = text.classified()
        let segment = try #require(classification.segments.firstIndex { $0.kind == .character })
        let map = AdventurePdfPiece(kind: .map, name: "Turm – Erdgeschoss", link: "[map]", sectionIndex: 0, removedSections: [0, 1])
        let wolf = AdventurePdfPiece(kind: .character, name: "Wolf", link: "[wolf]", sectionIndex: 1, removedSegments: [segment])

        let entries = AdventureRootModel.importedEntries(text: text, classification: classification, pictureLinks: [:], pieces: [wolf, map])

        #expect(entries.map(\.name) == ["Turm – Erdgeschoss"])
        #expect(entries.map(\.content) == ["[map] · [wolf]"])
    }

    @Test("The box next to a stat block (\"Erfahrungspunkte:\") is an entry of its own, behind the entry of the Character")
    func boxAfterStatBlockIsAnEntry() throws {
        let box = "Erfahrungspunkte:\n\nPro Kampf 10 EP, pro Stockwerk 10 EP."
        let text = AdventureText(sections: [Self.section("Der Wolf", Self.wolfStats + "\n\n" + box)], report: Self.report())
        let classification = text.classified()
        let segment = try #require(classification.segments.firstIndex { $0.kind == .character })
        let piece = AdventurePdfPiece(kind: .character, name: "Wolf", link: "[wolf]", sectionIndex: 0, removedSegments: [segment])

        let entries = AdventureRootModel.importedEntries(text: text, classification: classification, pictureLinks: [:], pieces: [piece])

        #expect(entries.map(\.name) == ["Wolf", "Erfahrungspunkte"])
        #expect(entries.map(\.content) == ["[wolf]", "Pro Kampf 10 EP, pro Stockwerk 10 EP."])
    }

    @Test("The text of a level behind a stat block is part of the Map, not of the entry of the creature")
    func levelTextBehindStatBlockLeavesTheCreatureSection() throws {
        let sections = [
            ("VIERTER STOCK - LABORATORIUM", "Dieser Raum beherbergt ein Labor mit diversen Apparaturen und Phiolen."),
            ("Bücherschwarm", Self.wolfStats + "\n\n2 Kristallgolems sind unter zwei Bodenplatten verborgen und greifen die SC an."),
        ]
        let text = AdventureText(sections: sections.map { Self.section($0.0, $0.1) }, report: Self.report())
        let classification = text.classified()
        let character = try #require(classification.segments.firstIndex { $0.kind == .character })
        let extra = try #require(classification.maps.first?.extra.first)
        let map = AdventurePdfPiece(kind: .map, name: "Erdgeschoss", link: "[map]", sectionIndex: 0, removedSections: [0], removedSegments: [extra.segmentIndex])
        let creature = AdventurePdfPiece(kind: .character, name: "Bücherschwarm", link: "[schwarm]", sectionIndex: 1, removedSegments: [character])

        let entries = AdventureRootModel.importedEntries(text: text, classification: classification, pictureLinks: [:], pieces: [map, creature])

        #expect(entries.map(\.name) == ["Erdgeschoss", "Bücherschwarm"])
        #expect(entries.map(\.content) == ["[map]", "[schwarm]"])
    }

    @Test("The heading of a box is one short line that ends in a colon")
    func boxHeading() {
        #expect(AdventureRootModel.boxHeading("Erfahrungspunkte:") == "Erfahrungspunkte")
        #expect(AdventureRootModel.boxHeading("  Pro Kampf:  ") == "Pro Kampf")
        #expect(AdventureRootModel.boxHeading("Pro Kampf EP/SC Turmsteiger – Turm von oben betreten 10 EP") == nil)
        #expect(AdventureRootModel.boxHeading("Ein sehr langer Titel mit vielen Worten:") == nil)
        #expect(AdventureRootModel.boxHeading("kleinbuchstabe:") == nil)
    }

    @Test("A name is found in the text whole or by its last part, and a short one is not looked for")
    func mentions() {
        #expect(AdventureRootModel.mentions("Siehe die Karte Erdgeschoss.", name: "Turm – Erdgeschoss"))
        #expect(AdventureRootModel.mentions("Würfle auf Zufallsbegegnungen.", name: "Zufallsbegegnungen"))
        #expect(!AdventureRootModel.mentions("Ein Raum.", name: "Turm – Erdgeschoss"))
        #expect(!AdventureRootModel.mentions("Keller und Hof.", name: "Hof"))
        #expect(!AdventureRootModel.mentions("", name: "Zufallsbegegnungen"))
    }

    // The runs on the real PDF fixtures (rule book, Drachenfeste) are in PdfExtractionTests/Import/PdfImportRunTests.

    @Test("An Adventure without tables makes no Table")
    func saveWithoutTables() async throws {
        let root = try await MockRoot.importTestData()
        let before = root.tableRoot.itemControllable.itemDataModel.items.count
        _ = await root.importAdventure(Self.content())
        #expect(root.tableRoot.itemControllable.itemDataModel.items.count == before)
    }

    @Test("An entry with no text gets only the line of links")
    func entryContent() {
        #expect(AdventureRootModel.entryContent(text: "", links: ["[a](b)"]) == "[a](b)")
        #expect(AdventureRootModel.entryContent(text: "", links: []) == "")
        #expect(AdventureRootModel.entryContent(text: "Text", links: ["[a](b)", "[c](d)"]) == "Text\n\n[a](b) · [c](d)")
    }
}

#endif
