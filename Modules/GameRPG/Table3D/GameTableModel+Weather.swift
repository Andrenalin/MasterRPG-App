// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import RealityKit
import SwiftUI
import WeatherRPG

// The weather the game master shows, in 3D over the map: rain or snow, clouds, stars and
// lightning, without the weather's photo. See `TableWeatherState` for when it shows.

extension GameTableModel {
    /// Whether the table draws weather over its current map: only one under open sky.
    var showsTableWeather: Bool {
        currentMapModel()?.hasOpenSky == true
    }

    /// Shows `weather` over the map, or removes it for `nil`. Idempotent: it runs again after
    /// each map change, since the weather covers the map's footprint.
    func updateWeather(_ weather: WeatherModel?, reduceMotion: Bool, dimFlashingLights: Bool) {
        weatherEffect.show(
            weather,
            in: weatherVolume,
            reduceMotion: reduceMotion,
            dimFlashingLights: dimFlashingLights
        )
    }

    /// The box over the map the weather fills, in the weather entity's parent space.
    var weatherVolume: WeatherVolume {
        let footprint = mapFootprint
#if os(visionOS)
        // On the table top, under the 1.5 m tall volume's ceiling.
        return WeatherVolume(
            width: footprint.width,
            depth: footprint.depth,
            floorY: 0,
            height: Self.volumeWeatherHeight,
            cloudOpacityLimit: Self.volumeCloudOpacityLimit
        )
#else
        // The camera looks down through the clouds: fainter clouds keep the map readable.
        return WeatherVolume(
            width: footprint.width,
            depth: footprint.depth,
            floorY: GameMetrics.tableThickness,
            height: Self.flatWeatherHeight,
            cloudOpacityLimit: Self.flatCloudOpacityLimit
        )
#endif
    }

    /// The map's plane on the table, or the largest map's before one is loaded.
    var mapFootprint: (width: Float, depth: Float) {
        // The plane the pins use, also for a map without a photo. See CODE_AUDIT_31 §5.15.
        guard let projection = MapTableProjection.make(
            mapModel: currentMapModel(),
            mapImage: currentMapImage,
            degrees: currentMapDegrees
        ) else { return (MapTableProjection.maxPlaneWidth, MapTableProjection.maxPlaneDepth) }
        return (projection.planeWidth, projection.planeDepth)
    }

    /// Adds the weather to the table: on the table top on visionOS, on the table's root on the
    /// camera-based table.
    func attachWeather() {
#if os(visionOS)
        renderer.tableTopEntity.addChild(weatherEffect.entity)
#else
        renderer.root.addChild(weatherEffect.entity)
#endif
    }

    private static let volumeWeatherHeight: Float = 0.5
    private static let volumeCloudOpacityLimit: Float = 0.9
    private static let flatWeatherHeight: Float = 0.35
    private static let flatCloudOpacityLimit: Float = 0.45
}

/// Keeps a table's 3D weather in step with the game master's table weather, the map under it
/// and the viewer's motion and flashing-light settings. Shared by the visionOS volume and the
/// camera-based table.
@MainActor
struct GameTableWeatherSync: ViewModifier {
    let root: GameRoot
    let game: GameTableModel?
    /// Off on an external display: the game master's own table plays the weather's sound.
    var playsSound = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDimFlashingLights) private var dimFlashingLights

    private struct Key: Equatable {
        let hasGame: Bool
        let weatherId: UUID?
        /// An edit of the shown weather shows too.
        let content: WeatherSceneContent?
        let mapId: UUID?
        let mapSize: CGSize?
        let mapDegrees: Double?
        let reduceMotion: Bool
        let dimFlashingLights: Bool
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: key, initial: true) { _, key in
                guard let game else { return }
                game.updateWeather(
                    key.weatherId.map { root.weatherRoot.gameWeather(itemId: $0) },
                    reduceMotion: key.reduceMotion,
                    dimFlashingLights: key.dimFlashingLights
                )
            }
            // The weather's ambient sound loops while it shows on the table.
            .weatherAmbientSound(root: root.weatherRoot, audioId: ambientAudioId)
    }

    private var ambientAudioId: UUID? {
        guard playsSound, game != nil, let weatherId = key.weatherId else { return nil }
        return root.weatherRoot.gameWeather(itemId: weatherId).ambientAudioId
    }

    private var key: Key {
        let weatherId = game?.showsTableWeather == true
            ? root.gameModel.playerController?.gameModel.tableWeather.visibleWeatherId
            : nil
        return Key(
            hasGame: game != nil,
            weatherId: weatherId,
            content: weatherId.map { WeatherSceneContent(root.weatherRoot.gameWeather(itemId: $0)) },
            mapId: game?.currentMapId,
            mapSize: game?.currentMapImage?.size,
            mapDegrees: game?.currentMapDegrees,
            reduceMotion: reduceMotion,
            dimFlashingLights: dimFlashingLights
        )
    }
}
#endif
