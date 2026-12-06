// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
@testable import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GeneratorRPG
import PdfRPG

/// "New Adventure from PDF": the model's choices and errors, and the Adventure that is saved.
@MainActor
@Suite("Adventure PDF import")
struct AdventurePdfImportTests {
    final class Recorder {
        var saved = 0
        var readCalls = 0
        var savedContent: PdfAdventureContent?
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
            read: { _ in
                recorder.readCalls += 1
                if wait { try await Task.sleep(for: .seconds(30)) }
                if let readError { throw readError }
                return content
            },
            save: { saved in
                recorder.saved += 1
                recorder.savedContent = saved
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

        let id = root.saveImportedAdventure(content)

        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        #expect(saved.name == "Der Turm")
        // The first section has no title: it is named after its page, never left blank.
        #expect(saved.entries.first?.name.contains("2") == true)
        #expect(saved.entries.dropFirst().map(\.name) == ["Die Halle", "Der Keller"])
        #expect(saved.entries.map(\.content) == ["Vor dem ersten Titel.", "Eine große Halle.", "Dunkel."])
        #expect(Set(saved.entries.map(\.id)).count == 3)
    }
}

#endif
