// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// What the link register holds for the photo and the character a map pin refers to.
@MainActor
struct MapPinLinkRegisterTests {
    private func emptyMap() -> MapModel {
        MapModel(id: UUID(), name: "Dungeon", entries: [], mapPins: [])
    }

    private func map(id: UUID, pins: [MapPinModel]) -> MapModel {
        MapModel(id: id, name: "Dungeon", entries: [], mapPins: pins)
    }

    @Test("A pin photo is registered as a link from the map to the photo")
    func pinPhotoIsRegistered() {
        let photoId = UUID()
        let old = emptyMap()
        let new = map(id: old.id, pins: [MapPinModel(id: UUID(), name: "Ogre", photoId: photoId)])

        let added = new.changedLinkRegisterModels(oldValue: old).added

        #expect(added.count == 1)
        #expect(added.first?.source.itemId == new.id)
        #expect(added.first?.source.typeId == .map)
        #expect(added.first?.destination.itemId == photoId)
        #expect(added.first?.destination.typeId == .photo)
    }

    @Test("A pin character is registered as a link from the map to the character")
    func pinCharacterIsRegistered() {
        let characterId = UUID()
        let old = emptyMap()
        let new = map(id: old.id, pins: [MapPinModel(id: UUID(), name: "Ogre", characterId: characterId)])

        let added = new.changedLinkRegisterModels(oldValue: old).added

        #expect(added.count == 1)
        #expect(added.first?.source.itemId == new.id)
        #expect(added.first?.source.typeId == .map)
        #expect(added.first?.destination.itemId == characterId)
        #expect(added.first?.destination.typeId == .value)
    }

    @Test("A pin with both a photo and a character registers both links")
    func pinPhotoAndCharacterAreRegistered() {
        let photoId = UUID()
        let characterId = UUID()
        let old = emptyMap()
        let new = map(id: old.id, pins: [MapPinModel(id: UUID(), name: "Ogre", photoId: photoId, characterId: characterId)])

        let added = new.changedLinkRegisterModels(oldValue: old).added

        #expect(Set(added.map(\.destination.itemId)) == [photoId, characterId])
        #expect(new.linkRegisterModels.count == 2)
    }

    @Test("Removing a pin, or clearing its photo and character, unregisters both links")
    func removedPinUnregistersLinks() {
        let photoId = UUID()
        let characterId = UUID()
        let pin = MapPinModel(id: UUID(), name: "Ogre", photoId: photoId, characterId: characterId)
        let withPin = map(id: UUID(), pins: [pin])
        var cleared = pin
        cleared.photoId = nil
        cleared.characterId = nil

        let withoutPin = map(id: withPin.id, pins: [])
        let withClearedPin = map(id: withPin.id, pins: [cleared])

        #expect(Set(withoutPin.changedLinkRegisterModels(oldValue: withPin).removed.map(\.destination.itemId)) == [photoId, characterId])
        #expect(Set(withClearedPin.changedLinkRegisterModels(oldValue: withPin).removed.map(\.destination.itemId)) == [photoId, characterId])
    }
}
#endif
