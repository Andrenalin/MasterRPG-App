// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// What a good readable outcome of one table generation looks like. Concepts are *concept groups*
/// as in the other evaluations: a group is matched when any of its terms appears, case and
/// diacritics ignored ("+1" and "+ 1" can stand for the same bonus).
struct TableOutcomeExpectation: Codable, Sendable, Equatable {
    /// Each group must appear in the name: what was generated, e.g. [["Rüstung"]].
    var nameConcepts: [[String]]
    /// Each group must appear in the name or the content: the rolled details that matter.
    var detailConcepts: [[String]]
    /// Terms the name must not contain: the plural of a list entry ("Rüstungen"), table names.
    var forbiddenInName: [String] = []
    /// Terms neither name nor content may contain: results that say "nothing", table names and
    /// codes, link labels.
    var forbiddenInOutcome: [String] = []
    /// Each list must appear in one group (its name and content together): the details that
    /// belong together, e.g. ["Bonus", "+2"]. A term may list alternatives with "|"
    /// ("Kurzschwert|kurzes Schwert"); "+ 2" counts as "+2".
    var groupConcepts: [[String]] = []
    /// Wording that reads better but is not required ("magisch" for a bonus from a magic table).
    /// Scored as its own metric, never failed.
    var preferredConcepts: [[String]] = []
}

/// The result of checking one `TableReadableOutcome` against the rules and the expectation.
struct TableOutcomeVerdict: Sendable, Equatable {
    let name: String
    let content: String
    /// Violations of the general rules (length, empty, name repeated).
    let ruleViolations: [String]
    /// Missing concepts and forbidden terms of the fixture.
    let expectationViolations: [String]
    /// Share of name and detail concepts found, 0...1.
    let conceptScore: Double
    /// Share of the preferred concepts found, 0...1 (1 when there are none).
    let preferredScore: Double

    var violations: [String] { ruleViolations + expectationViolations }
    var passed: Bool { violations.isEmpty }
}

/// Scores one readable outcome. Pure, so the rules are unit-tested without Apple Intelligence.
struct TableOutcomeEvaluator: Sendable {
    /// The writer asks for 1 to 4 words; one more is tolerated ("Trank der kleinen Heilung").
    var maximumNameWords = 5
    /// The groups joined; a long weapon has five groups of three words.
    var maximumContentWords = 35
    var maximumGroups = 7
    var maximumGroupNameWords = 3
    var maximumGroupContentWords = 12
    /// Words that make a name about the table instead of the thing.
    var genericNameWords: Set<String> = ["table", "tabelle", "result", "ergebnis", "outcome"]

    func evaluate(_ outcome: TableReadableOutcome?, expectation: TableOutcomeExpectation) -> TableOutcomeVerdict {
        guard let outcome else {
            return TableOutcomeVerdict(
                name: "", content: "",
                ruleViolations: ["no outcome (name empty or too long)"],
                expectationViolations: [],
                conceptScore: 0,
                preferredScore: 0
            )
        }
        let name = outcome.name
        let content = outcome.content
        let both = name + " " + content

        var rules: [String] = []
        let nameWords = Self.words(in: name)
        if nameWords.isEmpty {
            rules.append("name is empty")
        }
        if nameWords.count > maximumNameWords {
            rules.append("name has \(nameWords.count) words, allowed are \(maximumNameWords)")
        }
        if Self.words(in: content).count > maximumContentWords {
            rules.append("content has more than \(maximumContentWords) words")
        }
        if let generic = nameWords.first(where: { genericNameWords.contains($0.lowercased()) }) {
            rules.append("name contains the generic word '\(generic)'")
        }
        if !content.isEmpty, content.localizedCaseInsensitiveCompare(name) == .orderedSame {
            rules.append("content repeats the name")
        }
        if outcome.groups.count > maximumGroups {
            rules.append("\(outcome.groups.count) groups, allowed are \(maximumGroups)")
        }
        for group in outcome.groups {
            if Self.words(in: group.name).count > maximumGroupNameWords {
                rules.append("group name '\(group.name)' is longer than \(maximumGroupNameWords) words")
            }
            if Self.words(in: group.content).count > maximumGroupContentWords {
                rules.append("group '\(group.name)' is longer than \(maximumGroupContentWords) words")
            }
        }
        let groupNames = outcome.groups.map { $0.name.lowercased() }.filter { !$0.isEmpty }
        if Set(groupNames).count < groupNames.count {
            rules.append("a group name repeats")
        }

        var expectations: [String] = []
        var found = 0
        for group in expectation.nameConcepts {
            if Self.contains(name, anyOf: group) {
                found += 1
            } else {
                expectations.append("name lacks \(group)")
            }
        }
        for group in expectation.detailConcepts {
            if Self.contains(both, anyOf: group) {
                found += 1
            } else {
                expectations.append("outcome lacks \(group)")
            }
        }
        let groupTexts = outcome.groups.map { Self.normalized("\($0.name) \($0.content)") }
        for terms in expectation.groupConcepts {
            if groupTexts.contains(where: { text in terms.allSatisfy { Self.contains(text, anyOf: Self.alternatives($0)) } }) {
                found += 1
            } else {
                expectations.append("no group has \(terms)")
            }
        }
        for term in expectation.forbiddenInName where name.localizedStandardContains(term) {
            expectations.append("name contains '\(term)'")
        }
        for term in expectation.forbiddenInOutcome where both.localizedStandardContains(term) {
            expectations.append("outcome contains '\(term)'")
        }

        let required = expectation.nameConcepts.count + expectation.detailConcepts.count + expectation.groupConcepts.count
        let preferredFound = expectation.preferredConcepts.filter { Self.contains(both, anyOf: $0) }.count
        return TableOutcomeVerdict(
            name: name,
            content: content,
            ruleViolations: rules,
            expectationViolations: expectations,
            conceptScore: required == 0 ? 1 : Double(found) / Double(required),
            preferredScore: expectation.preferredConcepts.isEmpty
                ? 1
                : Double(preferredFound) / Double(expectation.preferredConcepts.count)
        )
    }

    static func contains(_ text: String, anyOf group: [String]) -> Bool {
        group.contains { text.localizedStandardContains($0) }
    }

    /// "+ 2" as "+2", so a bonus counts however it is spaced.
    static func normalized(_ text: String) -> String {
        text.replacing(#/\+\s+/#, with: "+")
    }

    static func alternatives(_ term: String) -> [String] {
        term.split(separator: "|").map(String.init)
    }

    static func words(in text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace)
    }
}

#endif
