// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import RuleRPG

/// CODE_AUDIT_31 §7.3: the Rule metadata editor saved the whole Rule on every keystroke.
@MainActor
@Suite("Code audit 31: Rule metadata draft")
struct CodeAudit31RuleMetadataTests {
    @Test("Thirty keystrokes are one save")
    func typingIsOneSave() {
        let draft = RuleMetadataDraftModel()
        let itemId = UUID()
        draft.reset(itemId: itemId, metadata: .empty)
        var saves: [RuleSourceMetadata] = []

        for character in "A thirty character system name" {
            draft.metadata.systemTitle.append(character)
        }
        draft.commit { _, metadata in saves.append(metadata) }
        draft.commit { _, metadata in saves.append(metadata) }

        #expect(saves.map(\.systemTitle) == ["A thirty character system name"])
    }

    @Test("A sync while typing keeps the typed text; another Rule takes its own")
    func syncDoesNotOverwriteTyping() {
        let draft = RuleMetadataDraftModel()
        let itemId = UUID()
        draft.reset(itemId: itemId, metadata: .empty)
        draft.metadata.packageName = "Typed"
        var synced = RuleSourceMetadata.empty
        synced.packageName = "Synced"

        draft.reset(itemId: itemId, metadata: synced)
        #expect(draft.metadata.packageName == "Typed")

        draft.reset(itemId: UUID(), metadata: synced)
        #expect(draft.metadata.packageName == "Synced")
        #expect(!draft.hasChanges)
    }
}
#endif
