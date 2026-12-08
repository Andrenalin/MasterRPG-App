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

        let id = await root.saveImportedAdventure(content)

        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        let tableController = root.tableRoot.itemControllable
        let tables = tableController.itemDataModel.items.compactMap { tableController.itemSync(for: $0) as? TableModel }.filter { $0.category != .folder }
        let encounters = try #require(tables.first { $0.name == "Zufallsbegegnungen am Turm" })
        let weapons = try #require(tables.first { $0.name == "Hellebardenliste" })
        #expect(encounters.tableType == .dice)
        #expect(encounters.entries.map(\.name) == ["1-10", "11-20"])
        #expect(weapons.tableType == .list)
        // The text of the section stays; its entry ends with the link to the table on its page.
        let encountersLink = LinkBuilder.markdown(name: "Zufallsbegegnungen am Turm", module: .table, itemId: encounters.id)
        let weaponsLink = LinkBuilder.markdown(name: "Hellebardenliste", module: .table, itemId: weapons.id)
        #expect(saved.entries[1].content == "1-10: Wölfe\n\n11-20: Bären\n\n\(encountersLink)")
        #expect(saved.entries[0].content == "Eine große Halle.\n\n\(weaponsLink)")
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

        let id = await root.saveImportedAdventure(content)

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
        let link = LinkBuilder.markdown(name: "Der Wolf", module: .value, itemId: wolf.id)
        #expect(saved.entries[0].content.hasSuffix(link))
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

        let id = await root.saveImportedAdventure(content)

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
        let link = LinkBuilder.markdown(name: map.name, module: .map, itemId: map.id)
        #expect(saved.entries[0].content.contains(link))
        #expect(!saved.entries[1].content.contains(link))
        // Each room's entry links to its room on the Map.
        let rooms = map.entries.filter { !$0.isHexGrid }
        for (entry, room) in zip(saved.entries.dropFirst(), rooms) {
            #expect(entry.content.hasSuffix(LinkBuilder.markdown(name: room.name, module: .map, itemId: map.id, entryId: room.id)))
        }
    }

    @Test("Rooms that are paragraphs of one section all link from that section, after the link to the Map")
    func mapLinksOfParagraphRooms() {
        let picture = Self.picture("Turm – Keller", section: 0, use: .map(map: 0), data: Data())
        let map = AdventureMap(
            name: "Turm – Keller",
            rooms: [
                AdventureMapRoom(name: "1. Gruft", content: "Staub.", page: 2, sectionIndex: 4),
                AdventureMapRoom(name: "2. Gang", content: "Leer.", page: 2, sectionIndex: 4),
                AdventureMapRoom(name: "3. Tür", content: "Zu.", page: 2),
            ],
            sectionIndex: 4,
            picture: picture
        )
        let mapId = UUID()
        let roomIds = [UUID(), UUID(), UUID()]

        let links = AdventureRootModel.mapLinks(of: map, imported: MapPdfImportedMap(id: mapId, name: "Turm – Keller", mapIndex: 0, roomIds: roomIds))

        #expect(links.map(\.sectionIndex) == [4, 4, 4])
        #expect(links.map(\.link) == [
            LinkBuilder.markdown(name: "Turm – Keller", module: .map, itemId: mapId),
            LinkBuilder.markdown(name: "1. Gruft", module: .map, itemId: mapId, entryId: roomIds[0]),
            LinkBuilder.markdown(name: "2. Gang", module: .map, itemId: mapId, entryId: roomIds[1]),
        ])
    }

    /// What `PdfRootModel.adventureContent` hands over for the rule book: its text and the tables of its table sections.
    nonisolated static func ruleBookContent() async throws -> PdfAdventureContent {
        let url = try #require(ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"))
        let document = try #require(PDFDocument(url: url))
        let text = try await AdventurePdfText.read(document, readsImageText: false)
        let classification = text.classified()
        let found = try await TablePdfImport.readAll(document, pageNumbers: classification.pages(of: .table, in: text), adventureText: text, readsImageText: false)
        return PdfAdventureContent(name: "Dungeonslayers 4", text: text, tables: PdfTableContent(name: "Dungeonslayers 4", tables: found.dice, lists: found.lists))
    }

    /// The whole adventure run on the bestiary of the rule book (pages 114-135): the text reader, the table reader and the save,
    /// as `PdfRootModel.adventureContent` and `saveImportedAdventure` do them. The monsters are Characters, not Tables.
    @Test("The adventure run on the rule book creates the monsters as Characters and makes no Table of them")
    func ruleBookMonsters() async throws {
        let content = try await Self.ruleBookContent()
        let root = try await MockRoot.importTestData()
        let charactersBefore = Set(root.characterRoot.itemControllable.itemDataModel.items)
        let tablesBefore = Set(root.tableRoot.itemControllable.itemDataModel.items)

        let id = await root.saveImportedAdventure(content)

        let characterController = root.characterRoot.itemControllable
        let created = characterController.itemDataModel.items.filter { !charactersBefore.contains($0) }.compactMap { characterController.itemSync(for: $0) as? ValueModel }
        let monsters = created.filter { $0.category != .folder }
        #expect(monsters.count >= 70, "\(monsters.count) Characters")
        let goblin = try #require(monsters.first { $0.name == "Goblin" })
        let values = Dictionary(goblin.entries.map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
        #expect(values["KÖR"] == "5")
        #expect(values["EP"] == "42")
        // They are in one folder named like the PDF.
        let folder = try #require(created.first { $0.category == .folder })
        #expect(folder.name == "Dungeonslayers 4")
        #expect(goblin.parentId == folder.id)

        // No Table holds a stat block.
        let tableController = root.tableRoot.itemControllable
        let tables = tableController.itemDataModel.items.filter { !tablesBefore.contains($0) }.compactMap { tableController.itemSync(for: $0) as? TableModel }
        for table in tables {
            #expect(!table.entries.contains { ($0.content + " " + $0.name).contains("KÖR:") }, "\(table.name) holds a stat block")
        }

        // The entry of the section of the Goblin links to its Character.
        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        let link = LinkBuilder.markdown(name: "Goblin", module: .value, itemId: goblin.id)
        #expect(saved.entries.contains { $0.content.contains(link) })
    }

    /// The whole run from the PDF item, as "New Adventure from PDF" does it: the PDF of the Drachenfeste export is imported
    /// as a PDF item, read by `PdfRootModel.adventureContent` (with Vision) and saved. Its two levels become Maps with
    /// their rooms, and the Adventure links to the Maps and to each room on them.
    @Test("The adventure run on the Drachenfeste makes its two levels Maps and links the Maps and their rooms")
    func drachenfesteMaps() async throws {
        let root = try await MockRoot.importTestData()
        let url = try #require(ResourcesDebug.adventurePdfFixtureUrl(named: "Die Schrecken der Drachenfeste"))
        let pdfsBefore = Set(root.pdfRoot.itemControllable.itemDataModel.items)
        _ = try await root.pdfRoot.importControllable.importUrl(from: url).value
        let pdfController = root.pdfRoot.itemControllable
        let pdfId = try #require(pdfController.itemDataModel.items.first { !pdfsBefore.contains($0) && pdfController.itemSync(for: $0)?.category != .folder })
        let mapsBefore = Set(root.mapRoot.itemControllable.itemDataModel.items)

        let content = try await root.pdfImportSteps.read(pdfId) { _ in }
        let id = await root.saveImportedAdventure(content)

        let mapController = root.mapRoot.itemControllable
        let maps = mapController.itemDataModel.items.filter { !mapsBefore.contains($0) }
            .compactMap { mapController.itemSync(for: $0) as? MapModel }
            .filter { $0.category != .folder }
        let roomCounts = maps.map { $0.entries.filter { !$0.isHexGrid }.count }
        #expect(roomCounts.sorted() == [7, 15], "\(maps.map(\.name)) \(roomCounts)")
        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        let text = saved.entries.map(\.content).joined(separator: "\n")
        for map in maps {
            #expect(text.contains(LinkBuilder.markdown(name: map.name, module: .map, itemId: map.id)), "no link to \(map.name)")
            for room in map.entries where !room.isHexGrid {
                #expect(text.contains(LinkBuilder.markdown(name: room.name, module: .map, itemId: map.id, entryId: room.id)), "no link to \(room.name)")
            }
        }
    }

    @Test("An Adventure without tables makes no Table")
    func saveWithoutTables() async throws {
        let root = try await MockRoot.importTestData()
        let before = root.tableRoot.itemControllable.itemDataModel.items.count
        _ = await root.saveImportedAdventure(Self.content())
        #expect(root.tableRoot.itemControllable.itemDataModel.items.count == before)
    }

    @Test("A section with no text gets only the line of links")
    func entryContent() {
        let section = Self.section("Bild", "")
        #expect(AdventureRootModel.entryContent(of: section, links: ["[a](b)"]) == "[a](b)")
        #expect(AdventureRootModel.entryContent(of: section, links: []) == "")
    }
}

#endif
