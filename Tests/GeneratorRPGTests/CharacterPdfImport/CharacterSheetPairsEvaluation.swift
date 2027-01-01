// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// Stage 1 of the character import: every written name and value pair of a sheet, nothing else.
///
/// The ground truth is a file next to the sheet, `<name>.pairs.json`:
///
///     { "pairs": [ ["VOLK", "Gassner"], ["Flink", "RANG: I; EFFEKT: Laufen +1", "TALENT"] ] }
///
/// A pair is `[label, value]` or `[label, value, table]` (the table is the first header of the
/// table the pair is a row of). Case, accents and spacing do not matter, the order does not
/// matter, a pair that stands twice is listed twice. A sheet passes with 95% of its pairs found
/// and at most 5% extra. A sheet the algorithm cannot read (a
/// handwritten page, a rune font) has `"unsupported": "reason"` instead of pairs.
struct CharacterSheetPairsFile: Decodable {
    var unsupported: String?
    var pairs: [[String]]?
    /// Pairs the sheet has that no algorithm is asked to get right (an ambiguous printed table):
    /// found or not, they are neither missing nor extra.
    var ignore: [[String]]?

    var expected: [CharacterSheetPairKey] { Self.keys(pairs) }
    var ignored: Set<CharacterSheetPairKey> { Set(Self.keys(ignore)) }

    private static func keys(_ entries: [[String]]?) -> [CharacterSheetPairKey] {
        (entries ?? []).compactMap { entry in
            guard entry.count >= 2 else { return nil }
            return CharacterSheetPairKey(label: entry[0], value: entry[1], table: entry.count > 2 ? entry[2] : "")
        }
    }
}

struct CharacterSheetPairKey: Hashable, CustomStringConvertible {
    let label: String
    let value: String
    let table: String

    init(label: String, value: String, table: String) {
        self.label = CharacterImportScoring.normalized(label)
        self.value = CharacterImportScoring.normalized(value)
        self.table = CharacterImportScoring.normalized(table)
    }

    init(_ pair: CharacterSheetPair) {
        self.init(label: pair.label, value: pair.value, table: pair.table)
    }

    var description: String { "\(table.isEmpty ? "" : "[\(table)] ")\(label) = \(value)" }
}

enum CharacterSheetPairsScoring {
    /// A sheet passes with this share of the expected pairs found, and no more than this share of
    /// it as extra pairs. A form sheet has no reason to be below 100%; a text-only sheet is allowed
    /// a few misreads.
    static let requiredShare = 0.95

    struct Score: Equatable {
        var right = 0
        var expectedCount = 0
        /// Expected pairs that were not found, and found pairs that were not expected.
        var missing: [String] = []
        var extra: [String] = []

        var isPerfect: Bool { missing.isEmpty && extra.isEmpty }
        var isPassing: Bool {
            guard expectedCount > 0 else { return true }
            return Double(right) >= Double(expectedCount) * CharacterSheetPairsScoring.requiredShare
                && Double(extra.count) <= Double(expectedCount) * (1 - CharacterSheetPairsScoring.requiredShare)
        }
    }

    /// Compares as multisets: a pair that stands twice has to be found twice.
    static func score(expected: [CharacterSheetPairKey], found: [CharacterSheetPairKey], ignored: Set<CharacterSheetPairKey> = []) -> Score {
        var remaining: [CharacterSheetPairKey: Int] = [:]
        for key in found where !ignored.contains(key) { remaining[key, default: 0] += 1 }
        var score = Score()
        score.expectedCount = expected.count
        for key in expected {
            if let count = remaining[key], count > 0 {
                remaining[key] = count - 1
                score.right += 1
            } else {
                score.missing.append(key.description)
            }
        }
        for (key, count) in remaining where count > 0 {
            score.extra.append(contentsOf: Array(repeating: key.description, count: count))
        }
        score.extra.sort()
        return score
    }
}

extension CharacterSheetLibrary {
    static var groupsUrl: URL? { files.first { $0.lastPathComponent == "character-sheets-groups.json" } }
}

extension CharacterSheetFile {
    var pairsUrl: URL { url.deletingPathExtension().appendingPathExtension("pairs.json") }
}

/// Reads a sheet into pairs the way the import does.
@MainActor
func readCharacterSheetPairs(_ file: CharacterSheetFile) async throws -> [CharacterSheetPair] {
    if file.isImage {
        return try await CharacterSheetGeometryReader.pairs(ofImageAt: file.url).pairs
    }
    guard let document = PDFDocument(url: file.url) else { throw CharacterSheetEvaluationError.unreadable(file.name) }
    return try await CharacterSheetGeometryReader.pairs(of: document).pairs
}

/// Stage 1 on every real sheet: all pairs found, none missing, none extra.
///
///     TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1 xcodebuild test -scheme MasterRPG \
///       -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
///       -only-testing:GeneratorRPGTests/CharacterSheetPairsEvaluationTests
///
/// `TEST_RUNNER_CHARACTER_PDF_PAIRS_DUMP=<directory>` writes what is read as `<name>.pairs.json`
/// drafts to check against the sheet and move next to it.
@Suite(
    "Character sheet pairs evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: CharacterSheetEvaluationConfiguration.isEnabled, "Set TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1 and add sheets to RPGResourcesDebug/Resources/CharacterSheets")
)
@MainActor
struct CharacterSheetPairsEvaluationTests {
    @Test("Every written name and value pair of a sheet is found, and nothing else")
    func allPairs() async throws {
        let dumpDirectory = ProcessInfo.processInfo.environment["CHARACTER_PDF_PAIRS_DUMP"].map { URL(filePath: $0, directoryHint: .isDirectory) }
        var failures: [String] = []
        var totalRight = 0
        var totalExpected = 0
        try #require(CharacterSheetLibrary.hasSheets, "No sheets to evaluate")
        for file in CharacterSheetLibrary.sheets {
            let pairs = try await readCharacterSheetPairs(file)
            if let dumpDirectory {
                try Self.dump(pairs, of: file, to: dumpDirectory)
            }
            guard FileManager.default.fileExists(atPath: file.pairsUrl.path) else {
                print("EVAL pairs \(file.name): no ground truth (\(file.pairsUrl.lastPathComponent)), read \(pairs.count) pairs")
                continue
            }
            let truth = try JSONDecoder().decode(CharacterSheetPairsFile.self, from: Data(contentsOf: file.pairsUrl))
            if let reason = truth.unsupported {
                print("EVAL pairs \(file.name): unsupported (\(reason)), read \(pairs.count) pairs")
                continue
            }
            let expected = truth.expected
            let score = CharacterSheetPairsScoring.score(expected: expected, found: pairs.map(CharacterSheetPairKey.init), ignored: truth.ignored)
            totalRight += score.right
            totalExpected += expected.count
            print("EVAL pairs \(file.name): \(score.right)/\(expected.count) right, missing \(score.missing), extra \(score.extra)\(score.isPassing ? "" : "  <-- FAIL")")
            if !score.isPassing { failures.append(file.name) }
        }
        print("EVAL pairs total: \(totalRight)/\(totalExpected) right")
        #expect(totalExpected > 0, "No sheet has a ground truth")
        #expect(failures.isEmpty, "Sheets whose pairs differ from the ground truth: \(failures)")
    }

    private static func dump(_ pairs: [CharacterSheetPair], of file: CharacterSheetFile, to directory: URL) throws {
        let entries = pairs.map { pair -> [String] in
            pair.table.isEmpty ? [pair.label, pair.value] : [pair.label, pair.value, pair.table]
        }
        let data = try JSONSerialization.data(withJSONObject: ["pairs": entries], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: directory.appending(path: "\(file.name).pairs.json"))
    }
}


/// Phase 2 on the real sheets: the pairs of the ground truth go in, the group of each is compared
/// with the one the labelled list `character-sheets-groups.json` gives (a label or a table
/// title, written by hand). A sheet passes with 95% of its pairs in the right group.
///
///     TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1 xcodebuild test -scheme MasterRPG \
///       -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
///       -only-testing:GeneratorRPGTests/CharacterSheetGroupingEvaluationTests
@Suite(
    "Character sheet grouping evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: CharacterSheetEvaluationConfiguration.isEnabled, "Set TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1 and add sheets to RPGResourcesDebug/Resources/CharacterSheets")
)
struct CharacterSheetGroupingEvaluationTests {
    struct Labelled: Decodable {
        var labels: [String: String]
        var tables: [String: String]
    }

    @Test("Every pair of a sheet is in the right group")
    func groups() throws {
        let url = try #require(CharacterSheetLibrary.groupsUrl)
        let labelled = try JSONDecoder().decode(Labelled.self, from: Data(contentsOf: url))
        let labels = Dictionary(labelled.labels.map { (CharacterSheetVocabulary.key(of: $0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        let tables = Dictionary(labelled.tables.map { (CharacterSheetVocabulary.key(of: $0.key), $0.value) }, uniquingKeysWith: { first, _ in first })

        var failures: [String] = []
        var judged = 0
        for file in CharacterSheetLibrary.sheets where FileManager.default.fileExists(atPath: file.pairsUrl.path) {
            let truth = try JSONDecoder().decode(CharacterSheetPairsFile.self, from: Data(contentsOf: file.pairsUrl))
            guard truth.unsupported == nil else { continue }
            let pairs = (truth.pairs ?? []).filter { $0.count >= 2 }.map { CharacterSheetPair(label: $0[0], value: $0[1], page: 1, table: $0.count > 2 ? $0[2] : "") }
            let grouped = CharacterSheetGrouping.group(pairs)
            var right = 0
            var wrong: [String] = []
            var counted = 0
            for group in grouped.groups {
                for pair in group.pairs {
                    let expected = pair.table.isEmpty ? labels[CharacterSheetVocabulary.key(of: pair.label)] : tables[CharacterSheetVocabulary.key(of: pair.table)]
                    guard let expected else { continue }
                    counted += 1
                    if group.kind?.rawValue == expected { right += 1 } else { wrong.append("\(pair.label) -> \(group.kind?.rawValue ?? group.title) (expected \(expected))") }
                }
            }
            let share = counted == 0 ? 1 : Double(right) / Double(counted)
            print("EVAL groups \(file.name): \(right)/\(counted) right, wrong \(wrong)")
            judged += counted
            if share < 0.95 { failures.append(file.name) }
        }
        #expect(judged > 0, "No pair of any sheet has an expected group")
        #expect(failures.isEmpty, "Sheets with less than 95% of the pairs in the right group: \(failures)")
    }
}


/// Phase 3 on the real sheets: the sheets are read, grouped and ordered, and the order of the
/// entries in each group is compared with the order of the ground truth file (`<name>.pairs.json`
/// lists the pairs in the order a person reads the sheet; for the Cthulhu sheets, the skills are in
/// the sheet's printed order, column by column). A group passes with 95% of the neighbouring
/// entries in the truth's order. The groups must come in the order of their kinds.
///
///     TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1 xcodebuild test -scheme MasterRPG \
///       -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
///       -only-testing:GeneratorRPGTests/CharacterSheetOrderingEvaluationTests
@Suite(
    "Character sheet ordering evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: CharacterSheetEvaluationConfiguration.isEnabled, "Set TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1 and add sheets to RPGResourcesDebug/Resources/CharacterSheets")
)
@MainActor
struct CharacterSheetOrderingEvaluationTests {
    @Test("The entries of every group are in the order of the sheet, the groups in the order of their kinds")
    func order() async throws {
        var failures: [String] = []
        var judged = 0
        for file in CharacterSheetLibrary.sheets where FileManager.default.fileExists(atPath: file.pairsUrl.path) {
            let truth = try JSONDecoder().decode(CharacterSheetPairsFile.self, from: Data(contentsOf: file.pairsUrl))
            guard truth.unsupported == nil else { continue }
            let position = Dictionary(
                truth.expected.enumerated().map { ($0.element, $0.offset) },
                uniquingKeysWith: { first, _ in first }
            )
            let pairs = try await readCharacterSheetPairs(file)
            let ordered = CharacterSheetOrdering.ordered(CharacterSheetGrouping.group(pairs))

            // A ruled sheet names its sections itself: they stay where the sheet has them, not in the order of their kinds.
            let kinds = ordered.contains(where: \.fromSheet) ? [] : ordered.compactMap(\.kind)
            let kindsAreOrdered = kinds == kinds.sorted()
            var inOrder = 0
            var neighbours = 0
            for group in ordered {
                let positions = group.pairs.compactMap { position[CharacterSheetPairKey($0)] }
                for (a, b) in zip(positions, positions.dropFirst()) {
                    neighbours += 1
                    if a < b { inOrder += 1 }
                }
            }
            let share = neighbours == 0 ? 1 : Double(inOrder) / Double(neighbours)
            print("EVAL order \(file.name): \(inOrder)/\(neighbours) neighbours in order, groups \(kindsAreOrdered ? "in order" : "WRONG")")
            judged += neighbours
            if share < 0.95 || !kindsAreOrdered { failures.append(file.name) }
        }
        #expect(judged > 0, "No sheet has entries to compare the order of")
        #expect(failures.isEmpty, "Sheets whose order differs from the ground truth: \(failures)")
    }
}

#endif
