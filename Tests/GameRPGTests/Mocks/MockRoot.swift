// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
@testable import AdventureRPG
import DiceRPG
import Foundation
import ObjectiveC
import AudioRPG
@testable import GameRPG
import MapRPG
import PdfRPG
import PhotoRPG
import RPGResources
import RPGResourcesDebug
import SpaceRPG
import TableRPG
import CharacterRPG
import WeatherRPG

import Testing

/// Releases the module roots of a test `GameRoot` when the game root is released. The game root
/// owns this object through an associated object, so nothing else has to call it.
@MainActor
private final class ModuleRootReleaser {
    nonisolated(unsafe) static var associationKey: UInt8 = 0

    let roots: [any ItemRootControllable]

    nonisolated init(roots: [any ItemRootControllable]) {
        self.roots = roots
    }

    isolated deinit {
        for root in roots {
            root.releaseRootManager()
        }
    }
}

struct MockRoot {
    static func importTestData(into root: AdventureRootModel, name: String = ResourcesDebug.adventureTestData, itemCounter: Int = 3) async throws {

        let bundle = ResourcesDebug.bundle
        let url = bundle.url(forResource: name, withExtension: "gmz").unsafelyUnwrapped
        let task = await root.importController.importUrl(from: url)
        let _ = try await task.value
        await #expect(root.itemController.itemDataModel.items.count == itemCounter)
    }
    
    static func resetTestData(for root: AdventureRootModel) async throws {
        await root.resetData()
    }
    
    static func createGameRoot() async throws -> GameRoot {
        let audioRoot = await AudioRootModel.testRoot()
        let diceRoot = await DiceRootModel.testRoot()
        let pdfRoot = await PdfRootModel.testRoot()
        let photoRoot = await PhotoRootModel.testRoot()
        let spaceRoot = await SpaceRootModel.testRoot()
        let weatherRoot = await WeatherRootModel.testRoot(photoRoot: photoRoot, audioRoot: audioRoot)
        let tableRoot = await TableRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot)
        let characterRoot = await CharacterRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot)
        let mapRoot = await MapRootModel.testRoot(audioRoot: audioRoot, diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot, characterRoot: characterRoot, weatherRoot: weatherRoot)
        let adventureRoot = await AdventureRootModel.testRoot(audioRoot: audioRoot, diceRoot: diceRoot, mapRoot: mapRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, spaceRoot: spaceRoot, tableRoot: tableRoot, characterRoot: characterRoot, weatherRoot: weatherRoot)
        
        let gameRoot = await GameRoot(adventureRoot: adventureRoot, audioRoot: audioRoot, diceRoot: diceRoot, mapRoot: mapRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, spaceRoot: spaceRoot, tableRoot: tableRoot, characterRoot: characterRoot, weatherRoot: weatherRoot)
        // The test roots hold their own `RootManager`, which holds them: without this they are
        // never released and a run of the plan grows to about 10 GB.
        let releaser = ModuleRootReleaser(roots: [adventureRoot, audioRoot, diceRoot, mapRoot, pdfRoot, photoRoot, spaceRoot, tableRoot, characterRoot, weatherRoot])
        objc_setAssociatedObject(gameRoot, &ModuleRootReleaser.associationKey, releaser, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return gameRoot
    }
    
    static func resetGameController(for root: GameRoot) async throws {
        await root.adventureRoot.gameControllable.reset()
        await root.audioRoot.gameControllable.reset()
        await root.diceRoot.gameControllable.reset()
        await root.mapRoot.gameControllable.reset()
        await root.pdfRoot.gameControllable.reset()
        await root.photoRoot.gameControllable.reset()
        await root.spaceRoot.gameControllable.reset()
        await root.tableRoot.gameControllable.reset()
        await root.characterRoot.gameControllable.reset()
        await root.weatherRoot.gameControllable.reset()
    }

}
#endif
