// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import AudioRPG
@testable import PhotoRPG
@testable import WeatherRPG

/// The weather's ambient and lightning sounds: two optional links to Audio items.
@Suite("Weather sounds")
@MainActor
struct WeatherSoundTests {
    // MARK: - Model

    @Test("The sounds survive the package format, and a package without them decodes without sounds")
    func codableRoundTrip() throws {
        let ambientId = UUID()
        let lightningId = UUID()
        let model = WeatherModel.empty
        model.ambientAudioId = ambientId
        model.lightningAudioId = lightningId

        let decoded = try JSONDecoder().decode(WeatherModel.self, from: JSONEncoder().encode(model))
        #expect(decoded.ambientAudioId == ambientId)
        #expect(decoded.lightningAudioId == lightningId)

        let silent = try JSONDecoder().decode(WeatherModel.self, from: JSONEncoder().encode(WeatherModel.empty))
        #expect(silent.ambientAudioId == nil)
        #expect(silent.lightningAudioId == nil)
    }

    @Test("Copy, duplicate and the store snapshot keep the sounds")
    func copyDuplicateAndSnapshot() {
        let model = WeatherModel.empty
        model.ambientAudioId = UUID()
        model.lightningAudioId = UUID()

        for other in [model.copy(), model.duplicate(), WeatherSnapshot(model).makeModel()] {
            #expect(other.ambientAudioId == model.ambientAudioId)
            #expect(other.lightningAudioId == model.lightningAudioId)
        }
    }

    @Test("A changed sound is a weather change: the local edit moves the weather stamp")
    func soundMovesWeatherStamp() {
        let model = WeatherModel.empty
        let edited = model.copy()
        edited.ambientAudioId = UUID()
        #expect(model.hasDifferentWeather(than: edited))

        let stamp = model.weatherUpdate_.wrappedValue
        #expect(model.replace(with: edited))
        #expect(model.ambientAudioId == edited.ambientAudioId)
        #expect(model.weatherUpdate_.wrappedValue != stamp)
    }

    @Test("A weather without sounds keeps its wire version; a sound changes it")
    func contentVersion() {
        let model = WeatherModel.empty
        let version = model.contentVersion(photoVersion: 0)
        #expect(model.contentVersion(photoVersion: 0, ambientAudioVersion: nil, lightningAudioVersion: nil) == version)
        #expect(model.contentVersion(photoVersion: 0, ambientAudioVersion: 7) != version)
        #expect(model.contentVersion(photoVersion: 0, lightningAudioVersion: 7) != version)
        #expect(model.contentVersion(photoVersion: 0, ambientAudioVersion: 7) != model.contentVersion(photoVersion: 0, lightningAudioVersion: 7))
    }

    // MARK: - Links

    @Test("Each linked Audio is registered once, and stays registered while either sound links it")
    func linkRegistration() {
        let audioId = UUID()
        let old = WeatherModel.empty
        let new = old.copy()
        new.ambientAudioId = audioId
        new.lightningAudioId = audioId

        let added = new.changedLinkRegisterModels(oldValue: old).added
        #expect(added.map(\.destination) == [ItemRowModel(itemId: audioId, typeId: .audio)])

        let lightningOnly = new.copy()
        lightningOnly.ambientAudioId = nil
        let change = lightningOnly.changedLinkRegisterModels(oldValue: new)
        #expect(change.added.isEmpty)
        #expect(change.removed.isEmpty)

        let silent = lightningOnly.copy()
        silent.lightningAudioId = nil
        #expect(silent.changedLinkRegisterModels(oldValue: lightningOnly).removed.map(\.destination) == [ItemRowModel(itemId: audioId, typeId: .audio)])
    }

    @Test("collectLinks returns the sounds for Audio and only the photo for Photo")
    func collectLinksByModule() async throws {
        let root = WeatherRootModel.testRoot(photoRoot: PhotoRootModel.testRoot())
        let weatherId = await root.itemController.addNew(type: .scenario)
        let weather = try #require(root.itemController.itemSync(for: weatherId))
        let photoId = UUID()
        let ambientId = UUID()
        let lightningId = UUID()
        weather.photoId = photoId
        weather.ambientAudioId = ambientId
        weather.lightningAudioId = lightningId

        #expect(root.linkController.collectLinks(of: .photo, from: weatherId) == [photoId])
        #expect(Set(root.linkController.collectLinks(of: .audio, from: weatherId)) == [ambientId, lightningId])
        #expect(root.linkController.collectLinks(of: .dice, from: weatherId).isEmpty)
    }

    @Test("validateLinks clears a sound whose Audio is gone and keeps one that exists")
    func validateLinks() async throws {
        let root = WeatherRootModel.testRoot(photoRoot: PhotoRootModel.testRoot())
        let audioId = await root.audioRoot.itemController.addNew(type: .item)
        let weatherId = await root.itemController.addNew(type: .scenario)
        let weather = try #require(root.itemController.itemSync(for: weatherId))
        weather.ambientAudioId = UUID()
        weather.lightningAudioId = audioId

        root.linkController.validateLinks(on: weatherId)

        let after = try #require(root.itemController.itemSync(for: weatherId))
        #expect(after.ambientAudioId == nil)
        #expect(after.lightningAudioId == audioId)
    }

    @Test("Editing a sound registers the Audio link with the weather as source; validating a gone Audio removes it")
    func linkRegisterFollowsSounds() async throws {
        let root = WeatherRootModel.testRoot(photoRoot: PhotoRootModel.testRoot())
        let register = root.itemControllable.linkRegisterController
        let audioId = await root.audioRoot.itemController.addNew(type: .item)
        let weatherId = await root.itemController.addNew(type: .scenario)
        root.editController.add(ambientAudioId: audioId, itemId: weatherId, forceSave: false)

        let destination = ItemRowModel(itemId: audioId, typeId: .audio)
        #expect(register.isUsed(link: destination))
        #expect(register.model.items[audioId, default: []].map(\.source) == [ItemRowModel(itemId: weatherId, typeId: .weather)])

        root.audioRoot.itemController.itemDataModel.items.removeAll { $0 == audioId }
        root.audioRoot.itemController.itemDataModel.itemData[audioId] = nil
        root.linkController.validateLinks(on: weatherId)

        #expect(try #require(root.itemController.itemSync(for: weatherId)).ambientAudioId == nil)
        #expect(!register.isUsed(link: destination))
    }

    @Test("Deleting an Audio that is both sounds repairs the weather through the link register")
    func deletedAudioRepairsWeather() async throws {
        let root = WeatherRootModel.testRoot(photoRoot: PhotoRootModel.testRoot())
        let register = root.itemControllable.linkRegisterController
        let audioId = await root.audioRoot.itemController.addNew(type: .item)
        let weatherId = await root.itemController.addNew(type: .scenario)
        root.editController.add(ambientAudioId: audioId, itemId: weatherId, forceSave: false)
        root.editController.add(lightningAudioId: audioId, itemId: weatherId, forceSave: false)
        #expect(register.isUsed(link: ItemRowModel(itemId: audioId, typeId: .audio)))

        root.audioRoot.itemController.itemDataModel.items.removeAll { $0 == audioId }
        root.audioRoot.itemController.itemDataModel.itemData[audioId] = nil
        register.repairLinks(for: [ItemRowModel(itemId: audioId, typeId: .audio)])

        let after = try #require(root.itemController.itemSync(for: weatherId))
        #expect(after.ambientAudioId == nil)
        #expect(after.lightningAudioId == nil)
        #expect(register.model.items[audioId, default: []].isEmpty)
    }

    @Test("Exporting a weather takes its sounds along")
    func exportIncludesSounds() async throws {
        let root = WeatherRootModel.testRoot(photoRoot: PhotoRootModel.testRoot())
        await root.itemController.resetData()
        let ambientId = await root.audioRoot.itemController.addNew(type: .item)
        let lightningId = await root.audioRoot.itemController.addNew(type: .item)
        let unusedId = await root.audioRoot.itemController.addNew(type: .item)
        let weatherId = await root.itemController.addNew(type: .item)
        root.editController.add(ambientAudioId: ambientId, itemId: weatherId, forceSave: false)
        root.editController.add(lightningAudioId: lightningId, itemId: weatherId, forceSave: false)

        let ids = root.exportController.exporting(itemIds: ItemModuleIds(ids: [weatherId], module: .weather))
        let audioIds = try #require(ids.ids[.audio])
        #expect(audioIds.contains(ambientId))
        #expect(audioIds.contains(lightningId))
        #expect(!audioIds.contains(unusedId))
    }
}
#endif
