// @copyright André Trettin

import CoreRPG
import Foundation

/// Reads the ⚙ lines a Rule held its steps in into typed steps, once. The text of an entry keeps its words. An entry with
/// one line gets its step; with several, it becomes a group with a sub-entry for each. The ids of the new entries are the
/// same on every device, so a Rule that two devices read at the same time is not doubled.
enum RuleStepMigration {
    /// The entries with their lines read; `nil` when there is nothing to read.
    static func migrated(_ entries: [RuleEntryModel]) -> [RuleEntryModel]? {
        guard entries.contains(where: { $0.content.contains(RuleStepLines.marker) }) else { return nil }
        let parents = Set(entries.compactMap(\.parentId))
        let ids = Set(entries.map(\.id))
        var result: [RuleEntryModel] = []
        var changed = false
        for entry in entries {
            let (words, steps) = RuleStepLines.read(entry.content)
            guard !steps.isEmpty else {
                result.append(entry)
                continue
            }
            changed = true
            var updated = entry
            updated.content = words
            // Lines on an entry that has a step were written later by an older version: they say what it does now.
            if steps.count == 1, !parents.contains(entry.id) {
                updated.step = steps[0]
                result.append(updated)
                continue
            }
            if updated.step != nil { updated.step = nil }
            updated.kind = .group
            var children: [RuleEntryModel] = []
            for (number, step) in steps.enumerated() {
                let id = DeterministicUUID.uuid(hashing: "\(entry.id.uuidString)#rule-step-\(number)", version: .v5)
                // A step another device has made already is not made twice.
                guard !ids.contains(id) else { continue }
                children.append(RuleEntryModel(id: id, name: name(of: step), content: "", parentId: entry.id, step: step))
            }
            result.append(updated)
            result += children
        }
        return changed ? result : nil
    }

    private static func name(of step: RuleStep) -> String {
        if !step.name.isEmpty { return step.name }
        if step.kind == .add {
            return "\(step.amount.formatted(.number.sign(strategy: .always()))) \(step.options.joined(separator: ", "))"
        }
        if !step.options.isEmpty { return step.options.joined(separator: ", ") }
        return step.links.map { LinkBuilder.labels(in: $0) }.joined(separator: ", ")
    }
}
