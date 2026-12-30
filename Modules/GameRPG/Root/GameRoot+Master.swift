// @copyright André Trettin

import AdventureRPG
import CoreRPG
import DiceRPG
import Foundation
import GroupActivities
import os.log
import AudioRPG
import MapRPG
import PdfRPG
import PhotoRPG
import RuleRPG
import SpaceRPG
import TableRPG
import CharacterRPG
import SwiftUI
import WeatherRPG

// MARK: - Co-Master Game

extension GameRoot {
    /// Starts the game of `adventureId` as a Co-Master game: the host runs the game as ever, and its screen follows the story. The
    /// story is the decision tree of the Adventure; one that is none starts nothing.
    /// - Returns: whether the game started.
    @discardableResult
    func startCoMaster(adventureId: UUID, supporterTier: SupporterTier = .none) async -> Bool {
        // A stop that is still tearing the last game down would clear the story set below, and the host would get a plain
        // master game with everything visible.
        await awaitInFlightStop()
        // A start that is running is not joined: its game would be taken for a plain one.
        guard gameModel.gameConfig.state == .stopped, !isStartingMaster, !isStartingGame,
              let tree = adventureRoot.coMasterTree(for: adventureId) else { return false }
        gameModel.selectedAdventure = adventureId
        // Set first: the game screen picks the host's view when the game turns on.
        setCoMaster(CoMasterGameModel(tree: tree, adventureId: adventureId))
        await startMaster(supporterTier: supporterTier)
        guard gameModel.gameConfig.state == .started else {
            setCoMaster(nil)
            return false
        }
        return true
    }

    /// The one way the story of a Solo Game is set and cleared: the Battle Round then keeps the hidden pins from the
    /// host, who plays. See CODE_AUDIT_32 §5.15.
    func setCoMaster(_ model: CoMasterGameModel?) {
        gameModel.coMaster = model
        mapRoot.mapGameControllable.battleRoundSettings.isHostPlaying = model != nil
    }

    /// Plays the Solo Game again from its first step, after its end: the game stops and starts anew with the same Adventure and
    /// Character, so the maps are the Adventure's again (rooms hidden, creatures alive) and the story is at its start. Players who
    /// joined have to join again.
    /// - Returns: whether the new game started.
    @discardableResult
    func restartCoMaster() async -> Bool {
        // Marked before the first suspension: a second tap on "Restart" is refused.
        guard let coMaster = gameModel.coMaster, !coMaster.isWorking else { return false }
        coMaster.isWorking = true
        let adventureId = coMaster.adventureId
        let supporterTier = gameModel.gameConfig.master.supporterTier
        await stopGame()
        return await startCoMaster(adventureId: adventureId, supporterTier: supporterTier)
    }
}

// MARK: - Master Control Game

extension GameRoot {
    func startMaster(supporterTier: SupporterTier = .none) async {
        // Checked and set before the first suspension: a call that arrives while a start is
        // running is ignored, it neither starts a second game nor stops the one being started.
        // A start of either kind blocks the other: a Siri join racing a master start used to
        // tear the other down.
        guard !isStartingMaster, !isStartingGame else { return }
        isStartingMaster = true
        defer { isStartingMaster = false }
        await awaitInFlightStop()
        let generation = stopGeneration
        guard gameModel.gameConfig.state == .stopped else {
            await stopGame()
            return
        }
        guard let id = gameModel.selectedAdventure else {
            return
        }

        let adventureTitle = adventureRoot.networkTitle(for: id)
        let masterGameModel = MasterGameModel(
            id: UUID(),
            type: .master,
            name: gameMasterName,
            adventureId: id,
            adventureTitle: adventureTitle,
            supporterTier: supporterTier
        )
        var newConfig = gameModel.gameConfig
        newConfig.id = masterGameModel.id
        newConfig.master = masterGameModel
        gameModel.gameConfig = newConfig
        gameModel.startGameTime = Date.now
        #if os(visionOS)
        gameModel.shareState.isMaster = true
        #endif

        // Bonjour advertises the adventure title (falling back to "GameMaster"
        // when it's empty) plus the supporter tier, so browsing players see
        // what adventure they're joining rather than a generic device label.
        let advertisedName = adventureTitle.isEmpty ? gameMasterName : adventureTitle
        networkStore.resetName(name: advertisedName, supporterTier: supporterTier)
        networkProxyStore.resetName(name: advertisedName, supporterTier: supporterTier)
        networkStore.sharePlayStore.setup(audioCoordinator: audioRoot.audioCoordinatorPlayback)
        installAudioCoordinatorChangeHandler()

        await adventureRoot.adventureGameControllable.startGame(with: id)
        guard generation == stopGeneration else { return }
        gameModel.playerController = PlayerController(root: self, asGameMaster: true)
        gameModel.masterController = MasterController(root: self, asProxy: false)
        gameModel.tablePlayers = adventureRoot.adventureGameControllable.tablePlayers(for: id)
        // The host of a Solo Game plays too: its Character stands with the party.
        if let coMaster = gameModel.coMaster, let characterId = gameModel.selectedCharacter {
            (gameModel.tablePlayers, coMaster.hostTablePlayerId) = Self.addingHost(characterId: characterId, to: gameModel.tablePlayers)
        }

        gameModel.gameConfig.state = .started
        adventureRoot.startGame()

        await beginStatisticsSession(for: .master, at: gameModel.startGameTime)

        await gameModel.masterController?.start()
        if !gameModel.tablePlayers.isEmpty {
            // The table players' pins wait for the first shown map like a joined player's.
            await gameModel.masterController?.resetPlayers()
        }
        // The host of a Solo Game plays its Character: its dice, as for any player.
        if gameModel.coMaster != nil, let characterId = gameModel.selectedCharacter {
            await characterRoot.valueGameControllable.startGame(for: characterId)
            await diceRoot.diceGameControllable.setFocusDice(on: characterRoot.valueGameControllable.focusDice(for: characterId))
        } else {
            await diceRoot.diceGameControllable.setFocusDice(on: adventureRoot.adventureGameControllable.focusDice(for: id))
        }
        guard generation == stopGeneration else { return }
#if !os(tvOS)
        adventureRoot.donateStartGame(of: id)
#endif

        KeepAwakeModel.shared.acquire(.game)
    }
}
