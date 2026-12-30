// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
@testable import AdventureRPG
import DiceRPG
import Foundation
import AudioRPG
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

struct MockRoot {
    /// The roots of every module, without the sample library: for tests that save what they check themselves.
    static func emptyRoot() async -> AdventureRootModel {
        await TagController.preview.resetData()

        let audioRoot = await AudioRootModel.testRoot()
        let diceRoot = await DiceRootModel.testRoot()
        let pdfRoot = await PdfRootModel.testRoot()
        let photoRoot = await PhotoRootModel.testRoot()
        let spaceRoot = await SpaceRootModel.testRoot()
        let weatherRoot = await WeatherRootModel.testRoot(photoRoot: photoRoot)
        let tableRoot = await TableRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot)
        let characterRoot = await CharacterRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot)
        let mapRoot = await MapRootModel.testRoot(audioRoot: audioRoot, diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot, characterRoot: characterRoot)
        let root = await AdventureRootModel.testRoot(audioRoot: audioRoot, diceRoot: diceRoot, mapRoot: mapRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, spaceRoot: spaceRoot, tableRoot: tableRoot, characterRoot: characterRoot, weatherRoot: weatherRoot)
        
        await root.itemController.resetData()
        // The describing step of an import asks the on-device model: slow, one request at a time, and a different answer
        // each run. No test reads what it writes.
        await MainActor.run { root.describeImport = { _, _, _, _, _ in } }

        await root.setUp(root: RootManager(adventureRoot: root, audioRoot: audioRoot, characterRoot: characterRoot, diceRoot: diceRoot, generatorRoot: root, mapRoot: mapRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, ruleRoot: root.ruleRoot, spaceRoot: spaceRoot, tableRoot: tableRoot, weatherRoot: weatherRoot), context: nil)
        return root
    }

    static func importTestData(_ name: String = ResourcesDebug.adventureTestData, itemCounter: Int = 3) async throws -> AdventureRootModel {
        let root = await emptyRoot()

        let bundle = ResourcesDebug.bundle
        let url = bundle.url(forResource: name, withExtension: "gmz").unsafelyUnwrapped

        let task7 = await root.audioRoot.importControllable.importUrl(from: url)
        let _ = try await task7.value
        let task3 = await root.diceRoot.importControllable.importUrl(from: url)
        let _ = try await task3.value
        let task2 = await root.pdfRoot.importControllable.importUrl(from: url)
        let _ = try await task2.value
        let task4 = await root.photoRoot.importControllable.importUrl(from: url)
        let _ = try await task4.value
        let task9 = await root.spaceRoot.importControllable.importUrl(from: url)
        let _ = try await task9.value
        let task8 = await root.weatherRoot.importControllable.importUrl(from: url)
        let _ = try await task8.value
        let task5 = await root.tableRoot.importControllable.importUrl(from: url)
        let _ = try await task5.value
        let task6 = await root.characterRoot.importControllable.importUrl(from: url)
        let _ = try await task6.value
        let task10 = await root.mapRoot.importControllable.importUrl(from: url)
        let _ = try await task10.value

        let task = await root.importController.importUrl(from: url)
        let _ = try await task.value
        try await #require(root.itemController.itemDataModel.items.count == itemCounter)
        
        return root
    }
    
    static func resetTestData(for root: AdventureRootModel) async throws {
        await root.resetData()
    }
}
#endif
