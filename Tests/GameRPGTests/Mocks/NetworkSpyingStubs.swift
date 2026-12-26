// @copyright André Trettin

import CoreRPG
import Foundation
@testable import GameRPG
import Synchronization

// Test doubles that used to live in the GameRPG module behind `#if DEBUG`.
// See CODE_AUDIT_15 §9.8.

/// Test double (SpyingStub) for PlayerNetworkControllerDelegate protocol.
///
/// **Type**: Spy (records calls for verification)
///
/// **Usage**:
/// ```swift
/// let spy = PlayerNetworkControllerDelegateSpyingStub()
/// await spy.playerReady()
/// #expect(spy.calledReady == 1)
/// ```
///
/// The controller calls it from its own actor while a test polls it, so what it records is
/// behind a `Mutex`.
final class PlayerNetworkControllerDelegateSpyingStub: PlayerNetworkControllerDelegate, Sendable {
    private struct Calls {
        var lostMaster = 0
        var ready = 0
        var received = 0
        var lastReceivedData: Data?
    }

    private let calls = Mutex(Calls())

    // MARK: - Spy: Call Recording

    /// Number of times `playerLostMaster()` was called
    var calledLostMaster: Int { calls.withLock(\.lostMaster) }
    /// Number of times `playerReady()` was called
    var calledReady: Int { calls.withLock(\.ready) }
    /// Number of times `playerReceived(data:)` was called
    var calledReceived: Int { calls.withLock(\.received) }

    // MARK: - Spy: Captured Arguments

    /// Last data received in `playerReceived(data:)`
    var lastReceivedData: Data? { calls.withLock(\.lastReceivedData) }

    // MARK: - Protocol Methods

    func playerLostMaster() async {
        calls.withLock { $0.lostMaster += 1 }
    }

    func playerReceived(data: Data?) async {
        calls.withLock {
            $0.received += 1
            $0.lastReceivedData = data
        }
    }

    func playerReady() async {
        calls.withLock { $0.ready += 1 }
    }
}

/// Test-only spy that records the already encoded payload handed to a connection.
actor ConnectionControllableSpyingStub: ConnectionControllable {
    nonisolated let id: UUID

    private(set) var calledStartConnection = 0
    private(set) var calledCancel = 0
    private(set) var requestTypes: [GameMessageType] = []
    private(set) var responseTypes: [GameMessageType] = []
    private(set) var requestEncodedContents: [Data?] = []
    private(set) var responseEncodedContents: [Data?] = []

    init(id: UUID = UUID()) {
        self.id = id
    }

    func startConnection() {
        calledStartConnection += 1
    }

    func cancel() {
        calledCancel += 1
    }

    func request(type: GameMessageType, with content: MessageMapper?) {
        request(type: type, encodedContent: content?.encodeData())
    }

    func response(type: GameMessageType, with content: MessageMapper?) {
        response(type: type, encodedContent: content?.encodeData())
    }

    func request(type: GameMessageType, encodedContent: Data?) {
        requestTypes.append(type)
        requestEncodedContents.append(encodedContent)
    }

    func response(type: GameMessageType, encodedContent: Data?) {
        responseTypes.append(type)
        responseEncodedContents.append(encodedContent)
    }
}
