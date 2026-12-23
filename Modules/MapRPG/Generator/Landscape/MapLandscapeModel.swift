// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import Observation

/// "Generate Landscape": the questions, a live picture of the land they describe, and the step from "Create" to the saved map.
@MainActor @Observable
final class MapLandscapeModel {
    static let choiceId = "landscape"

    enum Phase: Equatable {
        case idle
        /// The questions are open.
        case asking
        case saving
        case finished(UUID)
        case failed
    }

    private(set) var phase: Phase = .idle
    var settings = MapLandscapeSettings()
    /// The land of the preview; `nil` until the first one is built.
    private(set) var result: MapLandscape?
    private(set) var preview: CGImage?

    private let save: @MainActor (MapLandscape, String, String) async -> UUID?
    /// "Create": saving.
    private(set) var task: Task<Void, Never>?
    private var buildTask: Task<Void, Never>?
    /// The answers the preview was built from, without what the land does not depend on.
    private var builtSettings: MapLandscapeSettings?

    /// The longer side of the preview picture, in pixels.
    private static let previewSide = 900.0

    /// - Parameter save: saves the land as a map with a name and a description and gives its id; `nil` when that failed.
    init(save: @escaping @MainActor (MapLandscape, String, String) async -> UUID?) {
        self.save = save
    }

    var isAsking: Bool {
        phase == .asking || phase == .saving
    }

    /// The map to open now.
    var mapIdToOpen: UUID? {
        guard case let .finished(mapId) = phase else { return nil }
        return mapId
    }

    /// The name of the map: the one typed, or the kind of land.
    var mapName: String {
        let typed = settings.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? String(localized: settings.kind.title) : typed
    }

    func begin() {
        guard phase == .idle else { return }
        settings.seed = Self.newSeed()
        settings.name = ""
        phase = .asking
        settingsChanged()
    }

    /// Builds the land and its picture again, off the main actor. The name builds nothing.
    func settingsChanged() {
        var key = settings
        key.name = ""
        guard key != builtSettings else { return }
        builtSettings = key
        buildTask?.cancel()
        buildTask = Task { [weak self] in
            let made = await Self.build(key, previewSide: Self.previewSide)
            // A newer answer is being built: this one is already old.
            guard !Task.isCancelled else { return }
            self?.result = made.landscape
            self?.preview = made.picture
        }
    }

    /// Waits for the preview of the latest answers.
    func waitForPreview() async {
        await buildTask?.value
    }

    @concurrent
    nonisolated private static func build(
        _ settings: MapLandscapeSettings, previewSide: Double
    ) async -> (landscape: MapLandscape, picture: CGImage?) {
        let landscape = MapLandscapeBuilder.build(settings)
        let canvas = landscape.raster.canvas
        let scale = previewSide / max(canvas.width, canvas.height)
        return (landscape, MapLandscapeRenderer.image(of: landscape, scale: scale))
    }

    /// Other land for the same answers.
    func shuffle() {
        settings.seed = Self.newSeed()
        settingsChanged()
    }

    private static func newSeed() -> UInt64 {
        UInt64.random(in: 1...UInt64(Int32.max))
    }

    func cancelAsking() {
        guard phase == .asking else { return }
        buildTask?.cancel()
        clearPreview()
        phase = .idle
    }

    /// Saves the land of the latest answers as a map.
    func create() {
        guard phase == .asking else { return }
        phase = .saving
        let name = mapName
        let scale = String(localized: settings.scale.title)
        let kind = String(localized: settings.kind.title)
        let hexes = settings.size.hexes
        let description = String(localized: "\(kind), \(scale), \(hexes.columns) × \(hexes.rows) hexes", bundle: .module)
        task = Task {
            await buildTask?.value
            if let result, let mapId = await save(result, name, description) {
                phase = .finished(mapId)
            } else {
                phase = .failed
            }
            task = nil
        }
    }

    func dismissResult() {
        clearPreview()
        phase = .idle
    }

    /// The land and its picture are large: they are not kept once the questions are closed.
    private func clearPreview() {
        builtSettings = nil
        result = nil
        preview = nil
    }
}

#endif
