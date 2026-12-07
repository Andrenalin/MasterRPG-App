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
import PdfRPG
import PhotoRPG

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
            read: { _, progress in
                recorder.readCalls += 1
                for report in recorder.readProgress { progress(report) }
                if wait { try await Task.sleep(for: .seconds(30)) }
                if let readError { throw readError }
                return content
            },
            save: { saved, progress in
                recorder.saved += 1
                recorder.savedContent = saved
                progress(AdventurePdfProgress(step: .savingPictures, completed: 0, total: saved.pictures.count))
                return UUID()
            },
            name: { _ in "Der Turm" }
        )
    }

    static func finish(_ model: AdventurePdfImportModel) async throws {
        try #require(await awaitCondition { !model.isRunning })
    }

    // MARK: - Model

    @Test("The PDF is chosen, its sheet closes, then the import starts")
    func choices() async throws {
        let recorder = Recorder()
        let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder))

        // A choice without the sheet is ignored.
        model.choosePdf(UUID())
        model.sheetDidDismiss()
        #expect(!model.isRunning)

        model.begin()
        #expect(model.isChoosing)
        model.choosePdf(UUID())
        #expect(!model.isChoosing)
        // The import waits until the sheet that closes has been dismissed.
        #expect(!model.isRunning)
        model.sheetDidDismiss()
        #expect(model.isRunning)
        try await Self.finish(model)

        guard case .finished(_, let name, let hasWarnings) = model.phase else {
            Issue.record("expected finished, got \(model.phase)")
            return
        }
        #expect(name == "Der Turm")
        #expect(!hasWarnings)
        #expect(recorder.saved == 1)
        #expect(recorder.savedContent?.text.sections.map(\.title) == ["Einleitung"])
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
        model.cancelChoosing()
        model.sheetDidDismiss()
        #expect(!model.isChoosing)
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

        model.dismissResult()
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

    @Test("Text that may be incomplete is saved and the alert says so")
    func warnings() async throws {
        for issue in [AdventureTextIssue.lostText, .brokenFlow] {
            let recorder = Recorder()
            let model = AdventurePdfImportModel(steps: Self.steps(recorder: recorder, content: Self.content(issues: [issue])))
            model.start(pdfId: UUID())
            try await Self.finish(model)
            guard case .finished(_, _, let hasWarnings) = model.phase else {
                Issue.record("expected finished for \(issue), got \(model.phase)")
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
        guard case .finished(_, _, let hasWarnings) = model.phase else {
            Issue.record("expected finished, got \(model.phase)")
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

        let id = await root.saveImportedAdventure(content)

        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        #expect(saved.name == "Der Turm")
        // The first section has no title: it is named after its page, never left blank.
        #expect(saved.entries.first?.name.contains("2") == true)
        #expect(saved.entries.dropFirst().map(\.name) == ["Die Halle", "Der Keller"])
        #expect(saved.entries.map(\.content) == ["Vor dem ersten Titel.", "Eine große Halle.", "Dunkel."])
        #expect(Set(saved.entries.map(\.id)).count == 3)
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

        let id = await root.saveImportedAdventure(content)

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
    }

    @Test("A section with no text gets only the line of links")
    func entryContent() {
        let section = Self.section("Bild", "")
        #expect(AdventureRootModel.entryContent(of: section, links: ["[a](b)"]) == "[a](b)")
        #expect(AdventureRootModel.entryContent(of: section, links: []) == "")
    }
}

#endif
