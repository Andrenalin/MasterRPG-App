// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

/// CODE_AUDIT_26 §6.1: a hostile `template.json` must not hang or crash the import.
@Suite("Foundry template decoder")
struct FoundryTemplateDecoderTests {
    private func template(named templates: [String: [String]], types: [String: [String]] = ["character": ["base"]]) -> FoundryJSONValue {
        var templateObjects: [String: FoundryJSONValue] = [:]
        for (name, parents) in templates {
            templateObjects[name] = .object([
                "templates": .array(parents.map { .string($0) }),
                "field_\(name)": .integer(1),
            ])
        }
        var actor: [String: FoundryJSONValue] = [
            "types": .array(types["character"]!.map { .string($0) }),
            "templates": .object(templateObjects),
        ]
        for subtype in types["character"]! {
            actor[subtype] = .object(["templates": .array(templates.keys.sorted().prefix(1).map { .string($0) })])
        }
        return .object(["Actor": .object(actor)])
    }

    @Test("A diamond-shaped chain with exponentially many paths resolves once per template")
    func diamondChainIsLinear() throws {
        // t_i lists [t_{i+1}, u_{i+1}] and u_{i+1} lists [t_{i+2}]: the number of paths from t_0
        // grows like Fibonacci, and `deduplicated` cannot collapse it. Without a memo table this
        // is millions of merges; with one it is two per level.
        let levels = 30
        func name(_ prefix: String, _ level: Int) -> String { "\(prefix)\(String(format: "%02d", level))" }
        var templates: [String: [String]] = [:]
        for level in 0..<levels {
            templates[name("t", level)] = [name("t", level + 1), name("u", level + 1)]
            templates[name("u", level + 1)] = [name("t", level + 2)]
        }
        templates[name("t", levels)] = []
        templates[name("t", levels + 1)] = []

        let schemas = try FoundryTemplateDecoder().decode(template(named: templates))

        #expect(schemas.count == 1)
        let expectedField = "field_t\(levels)"
        let hasField = schemas[0].fields.contains { field in field.path.hasSuffix(expectedField) }
        #expect(hasField)
    }

    @Test("Inheritance deeper than the cap is rejected instead of recursing")
    func deepChainIsRejected() {
        var templates: [String: [String]] = [:]
        let depth = FoundryTemplateDecoder.maximumInheritanceDepth + 10
        for level in 0..<depth {
            templates["t\(String(format: "%04d", level))"] = ["t\(String(format: "%04d", level + 1))"]
        }
        templates["t\(String(format: "%04d", depth))"] = []

        #expect(throws: FoundryImportError.self) {
            try FoundryTemplateDecoder().decode(template(named: templates))
        }
    }

    /// CODE_AUDIT_32 §6.1: each template is resolved at depth 2 here, so only counting what is kept stops it.
    @Test("A chain resolved one link at a time is rejected before it fills the memory", .timeLimit(.minutes(1)))
    func memoisedChainIsBounded() {
        func name(_ level: Int) -> String { "t\(String(format: "%04d", level))" }
        var templates: [String: FoundryJSONValue] = [:]
        for level in 0..<FoundryTemplateDecoder.maximumTemplateCount {
            var object: [String: FoundryJSONValue] = level > 0 ? ["templates": .array([.string(name(level - 1))])] : [:]
            for field in 0..<20 {
                object["field_\(level)_\(field)"] = .integer(1)
            }
            templates[name(level)] = .object(object)
        }
        let all = templates.keys.sorted().map { FoundryJSONValue.string($0) }
        let template = FoundryJSONValue.object(["Actor": .object([
            "types": .array([.string("character")]),
            "templates": .object(templates),
            "character": .object(["templates": .array(all)]),
        ])])

        #expect(throws: FoundryImportError.self) {
            try FoundryTemplateDecoder().decode(template)
        }
    }

    @Test("Openers and references that are never closed are read in one pass", .timeLimit(.minutes(1)))
    func unclosedOpeners() {
        let scripts = String(repeating: "<script ", count: 150_000)
        // The block scanner leaves them; the tag stripper behind it decides what is shown.
        _ = FoundryTextDecoder.plainText(fromHTML: scripts)

        let references = FoundryReferenceDecoder.decode(in: .object(["text": .string(String(repeating: "@Item[a]{", count: 100_000))]))
        // All the same reference.
        #expect(references.map(\.rawToken) == ["@Item[a]"])
    }

    @Test("A real cycle is still reported")
    func cycleIsRejected() {
        #expect(throws: FoundryImportError.self) {
            try FoundryTemplateDecoder().decode(template(named: ["a": ["b"], "b": ["a"]]))
        }
    }

    @Test("More subtypes than the cap are rejected before every one is flattened (CODE_AUDIT §6.2)")
    func tooManySubtypesAreRejected() {
        let subtypes = (0...FoundryTemplateDecoder.maximumSubtypeCount).map { "type\($0)" }

        #expect(throws: FoundryImportError.self) {
            try FoundryTemplateDecoder().decode(template(named: ["base": []], types: ["character": subtypes]))
        }
    }

    @Test("A realistic number of subtypes still decodes")
    func realisticSubtypeCountDecodes() throws {
        let subtypes = (0..<20).map { "type\($0)" }

        let schemas = try FoundryTemplateDecoder().decode(template(named: ["base": []], types: ["character": subtypes]))

        #expect(schemas.count == 20)
    }

    @Test("A repeated template name is merged once, at its last position")
    func duplicatesCollapseToTheLastOccurrence() {
        #expect(FoundryTemplateDecoder.deduplicated(["a", "b", "a", "c", "b"]) == ["a", "c", "b"])
    }
}
