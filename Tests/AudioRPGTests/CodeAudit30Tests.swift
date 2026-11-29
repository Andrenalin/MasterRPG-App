// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import AudioRPG

// MARK: - §5 Bugs

@MainActor
@Suite("Code audit 30 – AudioRPG bugs")
struct CodeAudit30AudioTests {
    @Test("A track link is named by the track's position in the playlist (§5.34)")
    func trackLinkNameHasItsPosition() {
        let first = AudioEntryModel(id: UUID(), audioId: UUID())
        let second = AudioEntryModel(id: UUID(), audioId: UUID())
        let playlist = AudioModel(id: UUID(), name: "Tavern", description: "", tags: [], category: .map, displayState: 0, fileUrl: nil, entries: [first, second])

        #expect(playlist.urlName(entryId: second.id) == "2: Tavern")
        #expect(playlist.urlName(entryId: first.id) == "1: Tavern")
    }
}

#endif
