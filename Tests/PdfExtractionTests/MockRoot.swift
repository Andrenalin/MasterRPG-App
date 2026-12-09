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

/// The whole app's roots with the Adventure test data, for the runs of a real PDF from the PDF item to the saved items.
struct MockRoot {
    static func importTestData(_ name: String = ResourcesDebug.adventureTestData, itemCounter: Int = 3) async throws -> AdventureRootModel {
        await TagController.preview.resetData()

        let audioRoot = await AudioRootModel.testRoot()
        let diceRoot = await DiceRootModel.testRoot()
        let pdfRoot = await PdfRootModel.testRoot()
        let photoRoot = await PhotoRootModel.testRoot()
        let spaceRoot = await SpaceRootModel.testRoot()
        let weatherRoot = await WeatherRootModel.testRoot(photoRoot: photoRoot, audioRoot: audioRoot)
        let tableRoot = await TableRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot)
        let characterRoot = await CharacterRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot)
        let mapRoot = await MapRootModel.testRoot(audioRoot: audioRoot, diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot, characterRoot: characterRoot)
        let root = await AdventureRootModel.testRoot(audioRoot: audioRoot, diceRoot: diceRoot, mapRoot: mapRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, spaceRoot: spaceRoot, tableRoot: tableRoot, characterRoot: characterRoot, weatherRoot: weatherRoot)

        await root.itemController.resetData()

        await root.setUp(root: RootManager(adventureRoot: root, audioRoot: audioRoot, characterRoot: characterRoot, diceRoot: diceRoot, generatorRoot: root, mapRoot: mapRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, ruleRoot: root.ruleRoot, spaceRoot: spaceRoot, tableRoot: tableRoot, weatherRoot: weatherRoot), context: nil)

        let bundle = ResourcesDebug.bundle
        let url = try #require(bundle.url(forResource: name, withExtension: "gmz"))

        _ = try await root.audioRoot.importControllable.importUrl(from: url).value
        _ = try await root.diceRoot.importControllable.importUrl(from: url).value
        _ = try await root.pdfRoot.importControllable.importUrl(from: url).value
        _ = try await root.photoRoot.importControllable.importUrl(from: url).value
        _ = try await root.spaceRoot.importControllable.importUrl(from: url).value
        _ = try await root.weatherRoot.importControllable.importUrl(from: url).value
        _ = try await root.tableRoot.importControllable.importUrl(from: url).value
        _ = try await root.characterRoot.importControllable.importUrl(from: url).value
        _ = try await root.mapRoot.importControllable.importUrl(from: url).value

        _ = try await root.importController.importUrl(from: url).value
        try await #require(root.itemController.itemDataModel.items.count == itemCounter)

        return root
    }
}
#endif
