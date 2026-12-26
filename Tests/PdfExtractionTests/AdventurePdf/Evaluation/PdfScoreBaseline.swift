// @copyright André Trettin

#if !os(tvOS)

import Foundation
import RPGResourcesDebug

/// The scores the fixtures reached the last time they were accepted (`scores.baseline.json` next to the fixtures). A run that
/// scores less than its baseline fails, a run that scores more tells so, so a change of a reader shows in the numbers at once,
/// not only when a score has fallen below its floor. Vision reads a little differently on each system, so the scores are kept per
/// platform.
///
/// To accept new scores run the truth test with `TEST_RUNNER_PDF_SCORES_UPDATE=<path>`: it writes the baseline there, merged
/// with the one that is bundled; copy the file to the fixtures folder.
struct PdfScoreBaseline: Codable, Sendable, Equatable {
    struct Entry: Codable, Sendable, Equatable {
        init(recall: Double? = nil, precision: Double? = nil, missing: [String]? = nil) {
            self.recall = recall
            self.precision = precision
            self.missing = missing
        }

        var recall: Double?
        var precision: Double?
        /// The accepted lines Vision reads off the pages that the text lacks (`AdventureCompletenessTests`), as Vision
        /// reads them. A different line that goes missing fails even when the count stays the same.
        var missing: [String]?
    }

    /// platform → fixture name → scores.
    var scores: [String: [String: Entry]] = [:]

    /// A score may be this much lower than the baseline (a different Vision build misreads a word or two).
    static let tolerance = 0.002

    static var platform: String {
        #if os(macOS)
        "macos"
        #elseif os(visionOS)
        "visionos"
        #else
        "ios-simulator"
        #endif
    }

    static var updatePath: String? { ProcessInfo.processInfo.environment["PDF_SCORES_UPDATE"] }

    /// The bundled baseline; empty when there is none.
    static func load() -> PdfScoreBaseline {
        guard let url = ResourcesDebug.adventurePdfScoresUrl, let data = try? Data(contentsOf: url) else { return PdfScoreBaseline() }
        return (try? JSONDecoder().decode(PdfScoreBaseline.self, from: data)) ?? PdfScoreBaseline()
    }

    func entry(for fixture: String) -> Entry? {
        scores[Self.platform]?[fixture]
    }

    /// What is wrong with `recall` and `precision` against the baseline of `fixture`: empty when nothing, or no baseline.
    func regression(of fixture: String, recall: Double, precision: Double) -> String? {
        guard let entry = entry(for: fixture) else { return nil }
        var problems: [String] = []
        if let baseRecall = entry.recall, recall < baseRecall - Self.tolerance {
            problems.append("recall \(Self.percent(recall)) is below the baseline \(Self.percent(baseRecall))")
        }
        if let basePrecision = entry.precision, precision < basePrecision - Self.tolerance {
            problems.append("precision \(Self.percent(precision)) is below the baseline \(Self.percent(basePrecision))")
        }
        return problems.isEmpty ? nil : problems.joined(separator: ", ")
    }

    /// Both scores are above the baseline.
    func improvement(of fixture: String, recall: Double, precision: Double) -> Bool {
        guard let entry = entry(for: fixture) else { return false }
        return recall > (entry.recall ?? 1) + Self.tolerance || precision > (entry.precision ?? 1) + Self.tolerance
    }

    /// The lines of `lines`, missing in the text of `fixture`, that the baseline does not accept; `nil` when there are
    /// none, or no baseline.
    func regression(ofMissing lines: [String], in fixture: String) -> String? {
        guard var accepted = entry(for: fixture)?.missing else { return nil }
        var new: [String] = []
        for line in lines {
            if let index = accepted.firstIndex(where: { Self.isSameLine($0, line) }) {
                accepted.remove(at: index)
            } else {
                new.append(line)
            }
        }
        return new.isEmpty ? nil : "\(new.count) missing lines are not in the baseline: \(new)"
    }

    private static func isSameLine(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    static func percent(_ value: Double) -> String {
        (value * 100).formatted(.number.precision(.fractionLength(1))) + " %"
    }

    /// Writes the scores of `fixture` for this platform into the file `PDF_SCORES_UPDATE` names, merged with what is there (or
    /// with the bundled baseline when the file does not exist yet). Nothing happens without that variable.
    static func record(fixture: String, recall: Double, precision: Double) {
        update(fixture: fixture) { $0.recall = rounded(recall); $0.precision = rounded(precision) }
    }

    /// Writes the missing lines of `fixture`, like `record(fixture:recall:precision:)`.
    static func record(fixture: String, missing: [String]) {
        update(fixture: fixture) { $0.missing = missing }
    }

    private static func update(fixture: String, _ change: (inout Entry) -> Void) {
        guard let path = updatePath else { return }
        let url = URL(fileURLWithPath: path)
        var baseline = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(PdfScoreBaseline.self, from: $0) } ?? load()
        var entry = baseline.scores[platform]?[fixture] ?? Entry()
        change(&entry)
        baseline.scores[platform, default: [:]][fixture] = entry
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(baseline) { try? data.write(to: url, options: .atomic) }
    }

    private static func rounded(_ value: Double) -> Double {
        (value * 10_000).rounded() / 10_000
    }
}

extension ResourcesDebug {
    /// `scores.baseline.json` of the `AbenteuerPDFextractor` fixtures; `nil` when there is none.
    static var adventurePdfScoresUrl: URL? {
        let bundle = pdfExtractionBundle
        let nested = bundle.url(forResource: "scores.baseline", withExtension: "json", subdirectory: "AbenteuerPDFextractor")
        return nested ?? bundle.url(forResource: "scores.baseline", withExtension: "json")
    }
}

#endif
