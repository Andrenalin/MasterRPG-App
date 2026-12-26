// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// A Map's version decides whether players get it again, so it has a value written down: change it only on purpose.
@Suite("Golden Map version values")
@MainActor
struct GoldenMapVersionTests {
    private let id = UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16))

    @Test("The content version of a Map is the same in every build")
    func contentVersion() {
        // A new Map gets random ids for its display settings, a stored one derives them from the Map's id.
        let display = DisplayConfigModel(id: id, tileCoordinates: [], border: DisplayBorderViewModel(id: id))
        let map = MapModel(id: id, name: "Keep", description: "Old walls.", displayConfig: display)

        #expect(MapUpdatePayload.contentVersion(of: map) == 8_760_884_112_345_135_521)
    }

    @Test("The version of a Map's pictures is the same in every build")
    func assetVersion() {
        #expect(MapAssetFingerprint(mapId: id, backgroundPhotoId: id, backgroundPhotoVersion: 7).version == 4_208_677_136_304_795_236)
    }
}
