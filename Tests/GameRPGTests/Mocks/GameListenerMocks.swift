// @copyright André Trettin

import Foundation
import Network

@testable import GameRPG

final class GameListenerAbstractionMock: ListenerManaging, @unchecked Sendable {
    var calledStopListening = 0
    @MainActor func stopListening() {
        calledStopListening += 1
    }

    var calledStartListening = 0
    @MainActor func startListening() {
        calledStartListening += 1
    }
}
