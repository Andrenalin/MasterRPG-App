// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import GroupActivities
import Synchronization
import Testing

@testable import GameRPG

/// What a device does with the Journal and the roster of a session: order, retry, replacement and the end of a session.
@Suite("SharePlay receive pipeline")
@MainActor
struct SharePlayReceivePipelineTests {
    private static let master = GameSenderModel(id: UUID(), role: .master, name: "Master", characterId: nil)
    private static let player = GameSenderModel(id: UUID(), role: .player, name: "Player", characterId: nil)

    private static func message(
        _ counter: Int, from sender: GameSenderModel = master, type: NetworkModules = .photo, id: UUID = UUID()
    ) -> GameNetworkModel {
        GameNetworkModel(
            counter: counter, proxyCounter: 0, type: .store, subType: .store, masterId: master.id, sender: sender,
            data: NetworkCodableDataType(id: id, type: type, version: 1, data: nil)
        )
    }

    /// An attachment of the Journal, which only the Journal can make. It counts its loads and can fail them.
    private final class Item: SharePlayJournalItem {
        let id = UUID()
        let message: GameNetworkModel
        let fails: Bool
        private let loads = Mutex(0)

        var loadCount: Int { loads.withLock { count in count } }

        init(_ message: GameNetworkModel, fails: Bool = false) {
            self.message = message
            self.fails = fails
        }

        var attachment: GroupSessionJournal.Attachment? { nil }

        func loadGameMetadata() async throws -> GameNetworkModel { message }

        func loadData() async throws -> Data {
            loads.withLock { $0 += 1 }
            if fails { throw CocoaError(.fileReadCorruptFile) }
            return Data("file \(message.counter)".utf8)
        }
    }

    @MainActor
    private final class Delegate: SharePlayControllerDelegate {
        var files: [Int] = []
        var failures: [Int] = []
        var skipped: Set<Int> = []
        var events: [String] = []

        func handleUpdate(_ model: GameNetworkModel, id: UUID) async {}
        func handleFileUpdate(_ model: GameNetworkModel) async { files.append(model.counter) }
        func handleFileLoadFailure(_ model: GameNetworkModel) async { failures.append(model.counter) }
        func shouldLoadFile(_ model: GameNetworkModel) async -> Bool { !skipped.contains(model.counter) }
        func sharePlayLostPlayer(id: UUID) async { events.append("lost \(id)") }
        func sharePlayLostConnection() async {}
        func sharePlaySessionConfigured() async { events.append("configured") }
        func sharePlayJoinedPlayer(id: UUID) async { events.append("joined \(id)") }
    }

    /// A controller that has a configured session, without a `GroupSession`.
    private func configured(_ delegate: Delegate) -> (RPGSharePlayController, UUID) {
        let controller = RPGSharePlayController()
        let sessionId = UUID()
        controller.sessionLifecycle.prepare(sessionId: sessionId)
        controller.sessionLifecycle.didRequestJoin(sessionId: sessionId)
        controller.configuredSessionId = sessionId
        controller.delegate = delegate
        controller.journalUploadWaitDelays = [.milliseconds(1)]
        return (controller, sessionId)
    }

    private func receive(_ items: [Item], in controller: RPGSharePlayController, sessionId: UUID) async {
        controller.receiveJournalSnapshot(items, sessionId: sessionId)
        await controller.journalDrainTask?.value
    }

    // MARK: - Order

    @Test("Attachments are ordered by counter, the game master's last, ties by id")
    func order() {
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()
        let high = UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID()
        func before(_ lhs: GameNetworkModel, _ lhsId: UUID, _ rhs: GameNetworkModel, _ rhsId: UUID) -> Bool {
            RPGSharePlayController.journalMetadataComesBefore(metadata: lhs, attachmentId: lhsId, metadata: rhs, attachmentId: rhsId)
        }

        #expect(before(Self.message(1), high, Self.message(2), low))
        #expect(!before(Self.message(2), low, Self.message(1), high))
        #expect(before(Self.message(9, from: Self.player), high, Self.message(1), low), "the master wins")
        #expect(!before(Self.message(1), low, Self.message(9, from: Self.player), high))
        #expect(before(Self.message(3), low, Self.message(3), high))
        #expect(!before(Self.message(3), low, Self.message(3), low))
    }

    @Test("A late joiner gets what the Journal holds in the order it was shown, each once")
    func lateJoin() async throws {
        let delegate = Delegate()
        let (controller, sessionId) = configured(delegate)
        let items = [3, 1, 2].map { Item(Self.message($0, type: .map)) }

        await receive(items, in: controller, sessionId: sessionId)
        #expect(await awaitCondition { delegate.files.count == 3 })
        await receive(items, in: controller, sessionId: sessionId)

        #expect(delegate.files == [1, 2, 3])
        #expect(items.map(\.loadCount) == [1, 1, 1])
    }

    @Test("A file the device holds is not downloaded, and its own publications are not either")
    func skips() async throws {
        let delegate = Delegate()
        delegate.skipped = [1]
        let (controller, sessionId) = configured(delegate)
        let held = Item(Self.message(1))
        let new = Item(Self.message(2))

        await receive([held, new], in: controller, sessionId: sessionId)
        #expect(await awaitCondition { delegate.files == [2] })

        #expect(held.loadCount == 0)
    }

    @Test("A download that fails is told and tried again with the next snapshot")
    func retry() async throws {
        let delegate = Delegate()
        let (controller, sessionId) = configured(delegate)
        let item = Item(Self.message(1, from: Self.player), fails: true)

        await receive([item], in: controller, sessionId: sessionId)
        #expect(await awaitCondition { delegate.failures == [1] })
        let first = item.loadCount
        await receive([item], in: controller, sessionId: sessionId)
        #expect(await awaitCondition { delegate.failures == [1, 1] })

        #expect(item.loadCount > first)
        #expect(delegate.files.isEmpty)
        // A failed load gives its bytes back: the player's budget still takes a whole one.
        let admitted = controller.journalLoadBudget.admit(GameLimits.maximumMessageBytes, from: Self.player.id)
        #expect(admitted)
    }

    @Test("A snapshot of a session that was replaced is not handled")
    func replacedSession() async {
        let delegate = Delegate()
        let (controller, sessionId) = configured(delegate)
        let next = UUID()
        controller.sessionLifecycle.prepare(sessionId: next)
        controller.configuredSessionId = next
        let item = Item(Self.message(1))

        await receive([item], in: controller, sessionId: sessionId)

        #expect(item.loadCount == 0)
        #expect(delegate.files.isEmpty)
    }

    // MARK: - Roster

    @Test("Joining announces the session once, then everyone there; changes follow")
    func roster() async {
        let delegate = Delegate()
        let (controller, sessionId) = configured(delegate)
        let me = UUID(), first = UUID(), second = UUID()

        #expect(await controller.enterJoinedState(sessionId: sessionId, activeParticipantIds: { [me, first] }, localParticipantId: me))
        #expect(await controller.enterJoinedState(sessionId: sessionId, activeParticipantIds: { [me, first] }, localParticipantId: me))
        #expect(delegate.events == ["configured", "joined \(first)"])

        controller.isActive = true
        delegate.events = []
        #expect(await controller.applyParticipants(sessionId: sessionId, activeParticipantIds: [me, second], localParticipantId: me))
        #expect(delegate.events == ["lost \(first)", "joined \(second)"])
    }

    @Test("Nothing is reported for a session that was replaced")
    func rosterOfReplacedSession() async {
        let delegate = Delegate()
        let (controller, sessionId) = configured(delegate)
        controller.configuredSessionId = UUID()

        #expect(await !controller.enterJoinedState(sessionId: sessionId, activeParticipantIds: { [] }, localParticipantId: UUID()))
        #expect(delegate.events.isEmpty)
    }
}
#endif
