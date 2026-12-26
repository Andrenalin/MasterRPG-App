// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Network
import os.log
import CoreRPG
import Synchronization
import Testing

@testable import GameRPG

/// The real master and player controllers over real Bonjour + TLS-PSK on loopback.
@Suite("End-to-end LAN join")
@MainActor
struct EndToEndJoinTests {
    /// Records what arrives, for the tests that send real frames.
    private final class Inbox: MasterNetworkControllerDelegate, PlayerNetworkControllerDelegate {
        private let received = Mutex<[Data]>([])
        private let lost = Mutex(0)

        var messages: [Data] { received.withLock { messages in messages } }
        var lostPlayers: Int { lost.withLock { count in count } }

        func masterLostPlayer(with _: ConnectionController.ID) async { lost.withLock { $0 += 1 } }
        func masterReady(for _: ConnectionController.ID) async {}
        func masterReceived(data: Data?, for _: ConnectionController.ID) async { record(data) }
        func playerLostMaster() async {}
        func playerReceived(data: Data?) async { record(data) }
        func playerReady() async {}

        private func record(_ data: Data?) {
            guard let data else { return }
            received.withLock { $0.append(data) }
        }
    }

    /// A joined player, its host, and what each of them received. The controllers hold their delegates weakly.
    private struct Table {
        let master: MasterNetworkController
        let player: PlayerNetworkController
        let masterInbox: Inbox
        let playerInbox: Inbox
    }

    private func makeTable() async throws -> Table {
        let masterInbox = Inbox()
        let playerInbox = Inbox()
        let (master, game) = try await makeHost(code: "4821", delegate: masterInbox)
        let player = PlayerNetworkController(name: "Player-\(UUID().uuidString.prefix(8))", delegate: playerInbox)
        try #require(await player.toggleConnection(to: game, passcode: "4821"))
        let connected = await awaitCondition { !master.networkModel.connections.isEmpty }
        try #require(connected)
        return Table(master: master, player: player, masterInbox: masterInbox, playerInbox: playerInbox)
    }

    private func send(_ data: Data, fromMasterOf table: Table) async {
        for connection in table.master.networkModel.connections {
            await connection.response(type: .gameData, encodedContent: data)
        }
    }

    /// Bytes that differ from one place to the next, so a shifted or cut frame cannot pass.
    private func file(of count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        for index in stride(from: 0, to: count, by: 4093) {
            bytes[index] = UInt8(truncatingIfNeeded: index / 4093 &+ 1)
        }
        if count > 0 { bytes[count - 1] = 0xA5 }
        return Data(bytes)
    }

    @Test("Files arrive whole and in the order they were sent, both ways")
    func filesInOrder() async throws {
        let table = try await makeTable()
        defer {
            table.master.stopStreaming()
            Task { await table.player.stop() }
        }
        let sent = [file(of: 3), file(of: 8_000_000), file(of: 1), file(of: 200_000)]

        for data in sent {
            await send(data, fromMasterOf: table)
        }
        await table.player.networkModel.connectionController?.request(type: .gameData, encodedContent: sent[1])

        let arrived = await awaitCondition(pollInterval: .milliseconds(20)) {
            table.playerInbox.messages.count == sent.count && table.masterInbox.messages.count == 1
        }
        #expect(arrived)
        #expect(table.playerInbox.messages == sent)
        #expect(table.masterInbox.messages == [sent[1]])
    }

    @Test("A frame at the limit arrives; one over it is left out and the connection goes on")
    func frameLimit() async throws {
        let table = try await makeTable()
        defer {
            table.master.stopStreaming()
            Task { await table.player.stop() }
        }
        let largest = file(of: GameLimits.maximumMessageBytes)

        await send(largest, fromMasterOf: table)
        await send(file(of: GameLimits.maximumMessageBytes + 1), fromMasterOf: table)
        await send(Data("after".utf8), fromMasterOf: table)

        let arrived = await awaitCondition(pollInterval: .milliseconds(100)) { table.playerInbox.messages.count == 2 }
        #expect(arrived)
        let messages = table.playerInbox.messages
        #expect(messages.map(\.count) == [largest.count, 5])
        #expect(messages.first == largest)
        #expect(table.player.networkModel.connectionState == .ready)
    }

    @Test("A player who leaves while a file is on its way gets the whole file or nothing, and the host notices")
    func disconnectMidDelivery() async throws {
        let table = try await makeTable()
        defer { table.master.stopStreaming() }
        let large = file(of: 40_000_000)

        await send(large, fromMasterOf: table)
        await table.player.stop()

        let noticed = await awaitCondition(pollInterval: .milliseconds(20)) {
            // More than one may be reported: a dialer racing two addresses can leave a second, short-lived connection.
            table.masterInbox.lostPlayers >= 1 && table.master.networkModel.connections.isEmpty
        }
        #expect(noticed)
        #expect(table.playerInbox.messages.allSatisfy { $0 == large })
    }

    private func makeHost(code: String, delegate: any MasterNetworkControllerDelegate = MasterNetworkControllerDelegateMock()) async throws -> (MasterNetworkController, BrowserGameModel) {
        let name = "JoinTest-\(UUID().uuidString.prefix(8))"
        let master = MasterNetworkController(
            name: name,
            delegate: delegate,
            listenerBuilder: MasterNetworkController.gameListenerBuilder(),
            hostingSessions: HostingSessionStore(storage: InMemoryJoinCodeStorage())
        )
        master.startStreaming(passcode: code)
        // The listener accepts joins once it is running; the advertisement follows with it.
        let isRunning = await awaitCondition(pollInterval: .milliseconds(20)) {
            master.networkModel.listenerStatus == .running
        }
        try #require(isRunning, "The host's listener did not start")
        let game = BrowserGameModel(id: UUID(), endpointName: name, connectionMode: .observer, sessionId: master.networkModel.sessionId)
        return (master, game)
    }

    @Test("Joining with the host's code succeeds")
    func joinWithRightCode() async throws {
        let (master, game) = try await makeHost(code: "4821")
        defer { master.stopStreaming() }
        let player = PlayerNetworkController(name: "Player", delegate: PlayerNetworkControllerDelegateSpyingStub())

        let joined = await player.toggleConnection(to: game, passcode: "4821")
        await player.stop()

        #expect(joined, "failure: \(String(describing: player.networkModel.joinFailure))")
    }

    @Test("A player reconnects when the master ends and restarts the game, and messages flow both ways")
    func playerReconnectsAfterMasterRestart() async throws {
        let masterDelegate = MasterNetworkControllerDelegateMock()
        let (master, game) = try await makeHost(code: "4821", delegate: masterDelegate)
        defer { master.stopStreaming() }
        let playerDelegate = PlayerNetworkControllerDelegateSpyingStub()
        let player = PlayerNetworkController(name: "Player-\(UUID().uuidString.prefix(8))", delegate: playerDelegate)
        defer { Task { await player.stop() } }
        #expect(await player.toggleConnection(to: game, passcode: "4821"))
        #expect(await exchangesMessages(master: master, masterDelegate: masterDelegate, player: player, playerDelegate: playerDelegate), "before the restart")

        master.stopStreaming()
        let lost = await waitFor(.lost, of: player, timeout: .seconds(15))
        master.startStreaming(passcode: "4821")
        let reconnected = await waitFor(.ready, of: player, timeout: .seconds(20))

        #expect(lost, "the player notices the master is gone")
        #expect(reconnected, "the restarted master redials the waiting player: \(player.networkModel.connectionState)")
        #expect(await exchangesMessages(master: master, masterDelegate: masterDelegate, player: player, playerDelegate: playerDelegate), "after the restart")
    }

    /// Sends one message each way over the current connections and waits for both to arrive.
    private func exchangesMessages(
        master: MasterNetworkController,
        masterDelegate: MasterNetworkControllerDelegateMock,
        player: PlayerNetworkController,
        playerDelegate: PlayerNetworkControllerDelegateSpyingStub
    ) async -> Bool {
        let masterReceived = masterDelegate.calledReceived
        let playerReceived = playerDelegate.calledReceived
        for connection in master.networkModel.connections {
            await connection.response(type: .gameData, encodedContent: Data("to player".utf8))
        }
        await player.networkModel.connectionController?.request(type: .gameData, encodedContent: Data("to master".utf8))
        let delivered = await awaitCondition(pollInterval: .milliseconds(20)) {
            masterDelegate.calledReceived > masterReceived && playerDelegate.calledReceived > playerReceived
        }
        if delivered { return true }
        Logger.networking.error("E2E: master received \(masterDelegate.calledReceived - masterReceived), player received \(playerDelegate.calledReceived - playerReceived), master connections \(master.networkModel.connections.count)")
        return false
    }

    private func waitFor(_ state: PlayerNetworkModel.ConnectionState, of player: PlayerNetworkController, timeout: Duration) async -> Bool {
        await awaitCondition(timeout: timeout, pollInterval: .milliseconds(20)) { player.networkModel.connectionState == state }
    }

    @Test("Joining with a different code fails as a bad code")
    func joinWithWrongCode() async throws {
        let (master, game) = try await makeHost(code: "4821")
        defer { master.stopStreaming() }
        let player = PlayerNetworkController(name: "Player", delegate: PlayerNetworkControllerDelegateSpyingStub())

        let joined = await player.toggleConnection(to: game, passcode: "1111")
        await player.stop()

        #expect(!joined)
        // A host with several addresses rejects the handshake on each of them, and the framework tries the next one without
        // reporting it: then only the join timeout ends the attempt, whose message asks to check the code. A host with one
        // address is reported as a bad code. Either way the player is not told that the host is unreachable.
        let failure = player.networkModel.joinFailure
        #expect(failure == .badCode || failure == .timedOut, "\(String(describing: failure))")
    }
}
#endif
