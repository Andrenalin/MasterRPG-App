// @copyright André Trettin

import CoreRPG
import Foundation
import os.log
import AdventureRPG
import AudioRPG
import CharacterRPG
import DiceRPG
import MapRPG
import PdfRPG
import PhotoRPG
import SpaceRPG
import TableRPG
import WeatherRPG

// MARK: - Map Messages

extension MasterController {
#if DEBUG
    /// A test affordance: real dispatch always goes through `handle(_:origin:)`, which calls
    /// the `origin`-based overload below directly.
    func handleMap(
        _ model: GameNetworkModel,
        connectionId: ConnectionController.ID? = nil
    ) async throws -> NetworkCodableDataType? {
        try await handleMap(
            model,
            origin: connectionId.map { GameMessageOrigin.direct($0) }
        )
    }
#endif

    /// Not `private` because `MasterController+MessageDispatch.swift`'s
    /// `handle(_:origin:)` also calls this directly, from a different file.
    func handleMap(
        _ model: GameNetworkModel,
        origin: GameMessageOrigin?
    ) async throws -> NetworkCodableDataType? {
        // Maps are session-memory presentations, not player-owned assets.
        // Acknowledgements therefore carry no availability meaning.
        guard !model.isAcknowledgement else { return nil }

        if model.isAssetRequest {
            // Only the map on show is served: a request for any other map id (a stale one, or a
            // made-up one) must not mark that map as unshared or send its package.
            // See CODE_AUDIT_26 §5.82.
            guard model.data.id == gameModel.latestShownMapId
                    || model.data.id == root.mapRoot.gameControllable.gameModel.currentItemId else {
                Logger.networking.debug("MasterController: Map request for \(model.data.id, privacy: .public) ignored, it is not the map on show")
                return nil
            }
            // A paused "Share Map" keeps the map private: the package is captured from the live
            // game map and carries what was revealed privately. The player asks again when
            // sharing resumes and the content and state go out.
            guard mayShareMapState(for: model.data.id) else {
                Logger.networking.debug("MasterController: Map request for \(model.data.id, privacy: .public) not answered while map sharing is paused")
                return nil
            }
            let package = try await cachedMapPackage(for: model.data.id)
            // Over the network a message is one frame: a larger package would be dropped on the way, and the player would
            // wait for a map that never arrives. Thrown, the request is answered with `.failed`. See CODE_AUDIT_32 §5.45.
            // Without an origin the answer goes to every connection, those of the network among them.
            switch origin {
            case .direct, .proxy, nil:
                let byteCount = package.data?.count ?? 0
                guard GameLimits.fitsOneMessage(payloadBytes: byteCount) else {
                    throw AssetRequestUnavailable.tooLarge(byteCount: byteCount)
                }
            case .sharePlay?, .file?:
                break
            }
            await send(
                type: .reveal,
                subtype: .show,
                updated: package,
                counter: model.counter,
                origin: origin,
                authoritativeMaster: true
            )
            // The package is followed by the live map, so the player syncs room visibility
            // and pins. Only the requester needs it: everyone else is up to date.
            await sendMapFollowUps(for: model.data.id, origin: origin, playerId: model.sender.id)
            return nil
        }

        if model.sender.role == .observer {
            await applyObserverPinMove(model)
            return nil
        }

        // A player never sends the state of a map: from a player this subtype asks to light or put out a light. No subtype of
        // its own, so the wire format stays and an older game master just ignores it.
        if model.type == .update, model.subType == .mapState {
            await applyPlayerLightSwitch(model)
            return nil
        }

        guard model.type == .update,
              model.subType == .mapPin,
              model.isPlayerGroupEvent
        else { return nil }

        let shownBefore = shownEntryIds(of: model.data.id)
        if root.mapRoot.mapGameControllable.updatePinIfCurrentGeneration(
            itemId: model.data.id,
            data: model.data,
            playerId: model.sender.id
        ) {
            // A light that opened hex cells changed the map's content: without the new state the next move of every player
            // is sent for the old content and dropped. See CODE_AUDIT_32 §5.14.
            let hasRevealed = shownEntryIds(of: model.data.id) != shownBefore
            // `updatePinIfCurrentGeneration` never copies the sender's
            // `healthPercent` (only location/isPhotoShared/isHighlighted) —
            // the master is the sole authority for it. Recomputing it
            // here (e.g. a player highlighting a new target) only
            // updates the master's own authoritative copy; without
            // rebroadcasting, every player — including the one who
            // just highlighted the pin — keeps showing the stale
            // value until an unrelated battle action happens to
            // broadcast next.
            let syncResult = root.mapRoot.mapGameControllable.synchronizeBattleDefenders(
                itemId: model.data.id,
                isGameMaster: true
            )
            #if !os(tvOS)
            root.gameModel.gameTableModel?.syncPawnsWithMapPins()
            #endif
            // A paused "Share Map" keeps the map state private; only the battle
            // round goes out. See CODE_AUDIT_19 §5.7.
            if syncResult.healthChanged || hasRevealed, mayShareMapState(for: model.data.id) {
                await send(
                    type: .update,
                    subtype: .mapState,
                    updated: root.mapRoot.mapGameControllable.networkMapUpdate(for: model.data.id),
                    authoritativeMaster: true
                )
            }
            if syncResult.healthChanged,
               let battleUpdate = root.mapRoot.mapGameControllable.networkBattleRoundUpdate(for: model.data.id) {
                await send(
                    type: .update,
                    subtype: .battleRound,
                    updated: battleUpdate,
                    authoritativeMaster: true
                )
            }
        }
        return nil
    }

    private func shownEntryIds(of mapId: UUID) -> [UUID] {
        (root.mapRoot.gameControllable.gameModel.itemData[mapId] as? MapModel)?.entries.filter(\.isShown).map(\.id) ?? []
    }

    /// An observer moved a player pin the game master gave it. Unlike a player's move it is no
    /// group event (nobody relays it), so the master applies it and sends the map state to
    /// everyone. An observer may only move such a pin: no pointer, no other pin.
    private func applyObserverPinMove(_ model: GameNetworkModel) async {
        guard model.type == .update,
              model.subType == .mapPin,
              model.data.type == .map,
              let incoming = MapPinModel.decodeData(of: model.data.data),
              let map = root.mapRoot.gameControllable.gameModel.itemData[model.data.id] as? MapModel,
              map.mapPins.first(where: { $0.id == incoming.id })?.isControlled(by: model.sender.id) == true,
              root.mapRoot.mapGameControllable.updatePinIfCurrentGeneration(
                  itemId: model.data.id,
                  data: model.data,
                  playerId: model.sender.id
              )
        else { return }

        _ = root.mapRoot.mapGameControllable.synchronizeBattleDefenders(
            itemId: model.data.id,
            isGameMaster: true
        )
        #if !os(tvOS)
        root.gameModel.gameTableModel?.syncPawnsWithMapPins()
        #endif
        guard mayShareMapState(for: model.data.id) else { return }
        await send(
            type: .update,
            subtype: .mapState,
            updated: root.mapRoot.mapGameControllable.networkMapUpdate(for: model.data.id),
            authoritativeMaster: true
        )
    }

    /// A player lights or puts out a light their pin stands next to; everyone gets the map state. The size cap and clock check
    /// are those of a pin move: this too is a small event decoded on the main actor.
    private func applyPlayerLightSwitch(_ model: GameNetworkModel) async {
        guard let payload = model.data.data,
              payload.count <= GameLimits.maximumGroupEventPayloadBytes,
              GameNetworkModel.acceptsEventTimestamp(model.timestamp),
              root.mapRoot.mapGameControllable.applyLightSwitch(model.data, itemId: model.data.id, playerId: model.sender.id)
        else { return }
        #if !os(tvOS)
        root.gameModel.gameTableModel?.syncPawnsWithMapPins()
        #endif
        guard mayShareMapState(for: model.data.id) else { return }
        await send(
            type: .update,
            subtype: .mapState,
            updated: root.mapRoot.mapGameControllable.networkMapUpdate(for: model.data.id),
            authoritativeMaster: true
        )
    }

    /// Whether the map's content and live state (room visibility, focus, pins) may go out now.
    /// A paused "Share Map" keeps them private: the map is marked as having unshared structure,
    /// and resuming or "Refresh Shared Map" sends everything. Every master send of map content or
    /// state that is not an explicit refresh goes through this check.
    /// See CODE_AUDIT_19 §5.7, CODE_AUDIT_20 §5.2.
    func mayShareMapState(for mapId: UUID) -> Bool {
        guard !root.mapRoot.rootModel.isMapStreaming else { return true }
        root.mapRoot.rootModel.mapsWithUnsharedStructure.insert(mapId)
        return false
    }
}
