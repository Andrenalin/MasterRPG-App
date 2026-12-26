// @copyright André Trettin

#if canImport(Testing)
import CoreData
import CoreRPG
import Foundation
import Testing

@testable import WeatherRPG

/// The sounds of a weather are two ids in the store; a lost one silences the weather on every device.
@Suite("Weather sounds in the store")
@MainActor
struct WeatherSoundStoreTests {
    private func weather(_ id: UUID, ambient: UUID?, lightning: UUID?) -> WeatherModel {
        WeatherModel(
            id: id, name: "Storm", description: "", tags: [], time: 0.5, cloudThickness: .ultra, stormType: .rain,
            rainAngle: 90, rainIntensity: 500, lightningFrequency: 60, lightningMaxBolts: 8, lightningForkProbability: 80,
            photoId: nil, ambientAudioId: ambient, lightningAudioId: lightning
        )
    }

    @Test("The ambient and the lightning sound are stored apart, and can be taken off again")
    func soundIds() async throws {
        let model = try #require(NSManagedObjectModel.mergedModel(from: [CoreRPG.Resources.bundle, WeatherRPG.Resources.bundle]))
        let container = NSPersistentContainer(name: "WeatherSounds-\(UUID().uuidString)", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in loadError = error }
        try #require(loadError == nil)
        let sut = DataController(context: container.newBackgroundContext(), token: NetworkModules.weather.token)
        let id = UUID(), ambient = UUID(), lightning = UUID()

        try sut.replaceSync(id: id, with: weather(id, ambient: ambient, lightning: lightning))
        try await sut.save()
        let stored = try #require(try await sut.fetch(id: id) as? WeatherModel)
        #expect(stored.ambientAudioId == ambient)
        #expect(stored.lightningAudioId == lightning)

        try sut.replaceSync(id: id, with: weather(id, ambient: nil, lightning: lightning))
        try await sut.save()
        let silenced = try #require(try await sut.fetch(id: id) as? WeatherModel)
        #expect(silenced.ambientAudioId == nil)
        #expect(silenced.lightningAudioId == lightning)
    }
}
#endif
