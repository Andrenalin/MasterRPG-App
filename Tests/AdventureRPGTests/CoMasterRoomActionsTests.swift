// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Foundation
import Testing

@testable import AdventureRPG

/// What a room of a Solo Game offers, as it is written in the room's entry.
@Suite("Co-Master room actions")
struct CoMasterRoomActionsTests {
    @Test("The lines of an entry are read; the description and every other line are none of their business")
    func readsLines() {
        let content = """
        A low hall with a table.

        Creatures: [Goblin](RPG://VALUES/0/\(UUID().uuidString)) ×2
        🔍 A coin lies in the dust.
        💀 A key hangs from a belt.
        👂 Something growls.
        🎲 Pick the lock | The lock clicks open. | The pick breaks.
        """
        let actions = CoMasterRoomActions(content: content)
        #expect(actions.search == "A coin lies in the dust.")
        #expect(actions.bodies == "A key hangs from a belt.")
        #expect(actions.listen == "Something growls.")
        #expect(actions.gamble == CoMasterRoomActions.Gamble(label: "Pick the lock", success: "The lock clicks open.", failure: "The pick breaks."))
        #expect(CoMasterRoomActions(content: "Just a room.").isEmpty)
    }

    @Test("A gamble needs its three parts")
    func gambleNeedsThreeParts() {
        #expect(CoMasterRoomActions(content: "🎲 Pick the lock | It opens.").gamble == nil)
        #expect(CoMasterRoomActions(content: "🎲 | It opens. | It jams.").gamble == nil)
        #expect(CoMasterRoomActions(content: "🔍").search == nil)
    }

    @Test("What is written reads back the same, on one line each")
    func roundTrip() {
        let actions = CoMasterRoomActions(
            search: "Dust\nand a coin.", bodies: "A key.", listen: "Growling.",
            gamble: .init(label: "Pick | the lock", success: "It opens.", failure: "It jams.")
        )
        #expect(actions.lines.count == 4)
        #expect(actions.lines.allSatisfy { !$0.contains("\n") })
        let read = CoMasterRoomActions(content: actions.lines.joined(separator: "\n"))
        #expect(read.search == "Dust and a coin.")
        #expect(read.gamble?.label == "Pick / the lock")
        #expect(read.bodies == "A key.")
        #expect(read.listen == "Growling.")
    }

    @Test("A d20 from the success roll on wins")
    func outcome() {
        let actions = CoMasterRoomActions(gamble: .init(label: "Climb", success: "Up.", failure: "Down."))
        #expect(actions.outcome(ofRoll: 10)?.isSuccess == false)
        #expect(actions.outcome(ofRoll: 10)?.text == "Down.")
        #expect(actions.outcome(ofRoll: CoMasterRoomActions.successRoll)?.isSuccess == true)
        #expect(actions.outcome(ofRoll: 20)?.text == "Up.")
        #expect(CoMasterRoomActions().outcome(ofRoll: 20) == nil)
    }
}
#endif
