// @copyright André Trettin

import Foundation
import Network
import os.log
import CoreRPG

// MARK: - Observe BrowserManager for Lost Connection

extension PlayerNetworkController {
    /// One stored `Observations` loop instead of re-arming `withObservationTracking` per
    /// change. It delivers every change for the task's lifetime, so a removal landing while
    /// an earlier batch is still being torn down is not missed. See CODE_AUDIT_18 §3.21.
    func observeRemovedConnection() {
        guard networkModel.model != nil else { return }
        let browser = browserManager
        networkModel.observeRemovalTask?.cancel()
        // The sequence holds the browser weakly and ends with it, so a controller released
        // without `stop()` cannot keep the browser and its Bonjour browse alive.
        // See CODE_AUDIT_20 §3.5.
        let changes = Observations<[BrowserGameModel], Never>.untilFinished { [weak browser] in
            guard let browser else { return .finish }
            return .next(browser.removed)
        }
        networkModel.observeRemovalTask = Task { @MainActor [weak self] in
            for await removed in changes {
                guard let self, !Task.isCancelled else { return }
                // `takeRemoved()` below empties the list, which is itself a change.
                guard !removed.isEmpty else { continue }
                await self.checkForRemoval()
            }
        }
    }

    func checkForRemoval() async {
        guard networkModel.model != nil else { return }
        // Called by the `Observations` loop above for every change, so nothing is re-armed
        // here. A removal that lands while this batch is torn down comes in as the next
        // change; `lostConnection(for:)` is idempotent via `markLostIfCurrent`.
        // See CODE_AUDIT_30 §9.3 (the comment described the old `withObservationTracking`).
        let removedGames = browserManager.takeRemoved()
        for game in removedGames {
            let endpoint = browserManager.nwEndpoint(for: game)
            await removedConnection(endpoint: endpoint)
        }
    }

    func removedConnection(endpoint: NWEndpoint) async {
        guard let model = networkModel.model else { return }
        Logger.playerNetworkController.debug("PlayerNetworkController: RemovedConnection \(endpoint.debugDescription, privacy: .private)")
        if model.endpoint == endpoint {
            guard let id = networkModel.connectionController?.id else { return }
            await lostConnection(for: id)
        }
    }
}
