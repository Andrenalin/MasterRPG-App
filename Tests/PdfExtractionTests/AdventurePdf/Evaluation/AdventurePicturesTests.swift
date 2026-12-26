// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// Phase 3 on the fixtures: the pictures of the PDF, their names, and what they are for.
///
/// `TEST_RUNNER_ADVENTURE_PICTURE_DUMP=<folder>` writes the pictures there as files, to look at.
@Suite("Adventure PDF pictures of the fixtures")
struct AdventurePicturesTests {
    /// What a person sees in the PDF, as least numbers.
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var pdfIndex = 0
        var minimumPictures: Int
        var maximumPictures: Int
        /// Parts of names (folded) that a picture has.
        var names: [String] = []
        var minimumMaps = 0
        var testDescription: String { name }
    }

    static let cases = [
        Case(name: "Der Turm des Sturmrufer", minimumPictures: 1, maximumPictures: 40, names: ["erste etage", "zweite etage"], minimumMaps: 2),
        Case(name: "Der verlassen Magierturm", minimumPictures: 1, maximumPictures: 40, names: ["erdgeschoss", "1. stock", "2. stock", "3. stock", "4. stock", "5. stock"], minimumMaps: 6),
        Case(name: "Angriff au f das Wurzelnest", pdfIndex: 1, minimumPictures: 1, maximumPictures: 60, names: ["ebene 1", "ebene 2"], minimumMaps: 2),
        Case(name: "Asche der Drachen", minimumPictures: 3, maximumPictures: 8, minimumMaps: 1)
    ]

    static let longCases = [
        Case(name: "Schrecken des Sternenmeers", minimumPictures: 1, maximumPictures: 150, minimumMaps: 6),
        Case(name: "Halle von Barcamar", minimumPictures: 1, maximumPictures: 150)
    ]

    @Test("The pictures of the short adventures", arguments: cases)
    func pictures(_ testCase: Case) async throws {
        try await check(testCase)
    }

    /// Collects what the readers tell, in order.
    @MainActor final class Reports {
        var all: [AdventurePdfProgress] = []
    }

    @Test("The readers tell their progress page by page, step by step, in order")
    func progress() async throws {
        let fixture = try AdventureGmzFixture.load(named: "Asche der Drachen")
        let document = try fixture.document(at: 0)
        let reports = Reports()
        let handler: AdventurePdfProgressHandler = { progress in reports.all.append(progress) }

        let text = try await AdventurePdfText.read(document, progress: handler)
        _ = try await AdventurePdfPictures.read(document, text: text, classification: text.classified(), progress: handler)

        let all = await reports.all
        let steps = all.map(\.step)
        // The steps come in order, each starting before the next.
        #expect(steps == steps.sorted { $0.rawValue < $1.rawValue })
        #expect(Set(steps).isSuperset(of: [.readingText, .readingImageText, .findingPictures]))
        // Within a step the count only grows, and every page is counted.
        for step in AdventurePdfProgress.Step.allCases {
            let counts = all.filter { $0.step == step }.map(\.completed)
            #expect(counts == counts.sorted(), "\(step)")
        }
        let pageCount = document.pageCount
        #expect(all.filter { $0.step == .readingText }.last?.completed == pageCount)
        #expect(all.filter { $0.step == .readingText }.allSatisfy { $0.total == pageCount })
        #expect(all.filter { $0.step == .readingImageText }.last?.completed == pageCount)
        #expect(all.filter { $0.step == .findingPictures }.last?.completed == pageCount)
        let extracting = all.filter { $0.step == .extractingPictures }
        #expect(extracting.last?.completed == extracting.last?.total)
        #expect(all.map(\.fraction) == all.map(\.fraction).sorted())
    }

    @Test("The pictures of the long books", arguments: longCases)
    func longBooks(_ testCase: Case) async throws {
        try await check(testCase)
    }

    private func check(_ testCase: Case) async throws {
        let fixture = try AdventureGmzFixture.load(named: testCase.name)
        let document = try fixture.document(at: testCase.pdfIndex)
        let (text, classification) = try await AdventureClassificationTests.classified(named: testCase.name, pdfIndex: testCase.pdfIndex)
        let found = try await AdventurePdfPictures.read(document, text: text, classification: classification)
        let pictures = AdventurePdfPictures.named(found, pdfName: testCase.name)

        print("PICTURES \(testCase.name): \(pictures.count)")
        let dump = ProcessInfo.processInfo.environment["ADVENTURE_PICTURE_DUMP"]
        for (index, picture) in pictures.enumerated() {
            print("PICTURES \(testCase.name) | #\(index) p\(picture.page) \(picture.pixelWidth)x\(picture.pixelHeight) \(picture.use) section=\(picture.sectionIndex.map(String.init) ?? "-") caption=\(picture.caption ?? "-") :: \(picture.name)")
            if let dump {
                let folder = URL(fileURLWithPath: dump).appending(path: testCase.name, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try picture.data.write(to: folder.appending(path: "\(index)-p\(picture.page).jpg"))
            }
        }

        #expect(pictures.count >= testCase.minimumPictures, "too few pictures: \(pictures.count)")
        #expect(pictures.count <= testCase.maximumPictures, "too many pictures: \(pictures.count)")
        #expect(pictures.allSatisfy { min($0.pixelWidth, $0.pixelHeight) >= AdventureImageSelection.minimumPixelSide })
        #expect(pictures.allSatisfy { !$0.data.isEmpty && !$0.name.isEmpty })
        #expect(Set(pictures.map(\.name)).count == pictures.count, "names are not unique")
        for part in testCase.names {
            #expect(pictures.contains { AdventureStatBlockRules.fold($0.name).contains(part) }, "no picture named like \(part)")
        }
        let maps = pictures.filter { picture in
            if case .map = picture.use { true } else { false }
        }
        #expect(maps.count >= testCase.minimumMaps, "too few maps: \(maps.count)")
    }
}

#endif
