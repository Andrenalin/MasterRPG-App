// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import Observation

/// What "Create" of the landscape wizard saves.
struct MapLandscapeSave: Sendable {
    var landscape: MapLandscape
    var name: String
    var description: String
    /// The words of the villages, towns and landmarks, numbered from 1.
    var places: [Int: MapPlaceWords]
    var languageCode: String
}

/// "Generate Landscape": the questions, a live picture of the land they describe, and the steps from "Create" to the saved
/// map.
@MainActor @Observable
final class MapLandscapeModel {
    static let choiceId = "landscape"

    enum Phase: Equatable {
        case idle
        /// The questions are open.
        case asking
        /// The model names the villages and towns.
        case writing
        case saving
        case finished(UUID)
        case failed
    }

    private(set) var phase: Phase = .idle
    var settings = MapLandscapeSettings()
    var writer = MapWriterChoice.preferred
    /// The language of the names and descriptions; the app's language until another is picked.
    var language = OutputLanguage.forCurrentLocale()
    /// What the game master wants the land to be about. Only the writing model reads it.
    var idea = ""
    /// What the land goes on from or is a detail of; `nil` for one from the Map list.
    private(set) var origin: MapLandscapeOrigin?
    /// Whether the questions are about a world, whose scale is given.
    private(set) var isWorld = false
    /// The land of the preview; `nil` until the first one is built.
    private(set) var result: MapLandscape?
    private(set) var preview: CGImage?
    /// How many settlements of the saved map the writer could not describe; the map opens once the game master has read it.
    private(set) var unwrittenPlaces = 0
    private(set) var writerFailure: String?

    private let save: @MainActor (MapLandscapeSave) async -> UUID?
    private let write: @Sendable (MapPlaceWriterRequest) async throws -> MapPlaceWriterResult
    /// "Create": writing and saving.
    private(set) var task: Task<Void, Never>?
    private var runId = UUID()
    private var buildTask: Task<Void, Never>?
    /// The answers the preview was built from, without what the land does not depend on.
    private var builtSettings: MapLandscapeSettings?

    /// The longer side of the preview picture, in pixels.
    private static let previewSide = 900.0

    /// - Parameter save: saves the land as a map and gives its id; `nil` when that failed.
    init(
        save: @escaping @MainActor (MapLandscapeSave) async -> UUID?,
        write: @escaping @Sendable (MapPlaceWriterRequest) async throws -> MapPlaceWriterResult = { try await MapPlaceWriter().write($0) }
    ) {
        self.save = save
        self.write = write
    }

    var isBusy: Bool {
        phase == .writing || phase == .saving
    }

    var isAsking: Bool {
        phase == .asking || isBusy
    }

    /// Whether the land has places to write about: every scale but a battlefield.
    var hasPlaces: Bool {
        settings.scale.hasSettlements && settings.hasRoads
    }

    /// The map to open now: the saved one, once there is nothing left to tell about it.
    var mapIdToOpen: UUID? {
        guard case let .finished(mapId) = phase, unwrittenPlaces == 0 else { return nil }
        return mapId
    }

    func begin() {
        guard phase == .idle else { return }
        // The last questions may have been about a world, which the Map list does not start with.
        if isWorld { settings = MapLandscapeSettings() }
        isWorld = false
        origin = nil
        builtSettings = nil
        settings.seed = Self.newSeed()
        settings.name = ""
        idea = ""
        phase = .asking
        settingsChanged()
    }

    /// The questions for a new world: a large land at the widest scale.
    func beginWorld() {
        guard phase == .idle else { return }
        isWorld = true
        origin = nil
        builtSettings = nil
        settings = MapLandscapeSettings()
        settings.scale = .world
        settings.kind = .continents
        settings.size = .huge
        settings.seed = Self.newSeed()
        idea = ""
        phase = .asking
        settingsChanged()
    }

    /// The questions for a map opened from another one, answered as far as that one says.
    func begin(settings: MapLandscapeSettings, origin: MapLandscapeOrigin?, language: OutputLanguage) {
        guard phase == .idle else { return }
        isWorld = false
        self.origin = origin
        builtSettings = nil
        self.settings = settings
        self.settings.name = ""
        self.settings.seed = Self.newSeed()
        self.language = language
        idea = ""
        phase = .asking
        settingsChanged()
    }

    /// Whether another arrangement of the answers can be asked for: the next map of a landscape is given.
    var canShuffle: Bool {
        if case let .beside(source) = origin { !source.keepsAnswers } else { true }
    }

    /// Whether the kind of land, its look and its features are taken over.
    var keepsLand: Bool {
        !canShuffle
    }

    /// Whether the scale and size are taken over.
    var keepsSize: Bool {
        if case .beside = origin { true } else { false }
    }

    /// Builds the land and its picture again, off the main actor. The name builds nothing.
    func settingsChanged() {
        if let origin {
            var decided = settings
            origin.decide(&decided)
            if decided != settings { settings = decided }
        }
        let origin = origin
        var key = settings
        key.name = ""
        guard key != builtSettings else { return }
        builtSettings = key
        buildTask?.cancel()
        buildTask = Task { [weak self] in
            let made = await Self.build(key, origin: origin, previewSide: Self.previewSide)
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
        _ settings: MapLandscapeSettings, origin: MapLandscapeOrigin?, previewSide: Double
    ) async -> (landscape: MapLandscape, picture: CGImage?) {
        let landscape = MapLandscapeBuilder.build(settings, inheritance: origin?.inheritance(for: settings) ?? .none)
        // Answers changed quickly: the picture of those that are old by now is not drawn.
        guard !Task.isCancelled else { return (landscape, nil) }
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

    /// The words of the generator's own tables for a land, in the language of `code`.
    static func tableTexts(for landscape: MapLandscape, typed: String, code: String?) -> MapPlaceTexts {
        MapGeneratorLanguage.with(code: code) {
            var tables = MapSettlementTexts(period: .fantasy, seed: landscape.settings.seed)
            var places: [Int: MapPlaceWords] = [:]
            for (index, settlement) in landscape.settlements.enumerated() {
                places[index + 1] = if let landmark = settlement.landmark {
                    tables.words(for: landmark)
                } else {
                    tables.words(forSettlement: settlement.isTown)
                }
            }
            let settings = landscape.settings
            let kind = MapGeneratorLanguage.string(settings.kind.title)
            let scale = MapGeneratorLanguage.string(settings.scale.title)
            let hexes = settings.size.hexes
            return MapPlaceTexts(
                title: typed.isEmpty ? kind : typed,
                summary: MapGeneratorLanguage.text("\(kind), \(scale), \(hexes.columns) × \(hexes.rows) hexes"),
                places: places
            )
        }
    }

    /// A name for a closer map that has none of its own: after its first own place, else after the map it is part of.
    static func closerName(of parent: String, place: String?, scale: MapLandscapeScale, code: String?) -> String {
        // The name of the map above may have been made this way itself.
        let base = place ?? parent.components(separatedBy: " – ").first ?? parent
        return MapGeneratorLanguage.with(code: code) { "\(base) – \(MapGeneratorLanguage.string(scale.title))" }
    }

    /// What the model is asked about the land.
    static func writerRequest(
        for landscape: MapLandscape, typed: String, idea: String, language: OutputLanguage, model: AdventureWriterModel,
        shared: Int = 0
    ) -> MapPlaceWriterRequest {
        MapPlaceWriterRequest(
            place: "landscape of \(landscape.settings.kind.rawValue)", setting: MapPeriod.fantasy.englishName, idea: idea, name: typed,
            language: language.englishName,
            spots: landscape.settlements.enumerated().dropFirst(shared).map {
                let town = landscape.settings.scale == .world ? "city" : "town"
                return MapPlaceWriterRequest.Spot(
                    number: $0.offset + 1, kind: $0.element.landmark?.writerName ?? ($0.element.isTown ? town : "village")
                )
            },
            model: model
        )
    }

    /// Writes the texts, then saves the land of the latest answers as a map.
    func create() {
        guard phase == .asking else { return }
        let model = hasPlaces ? writer.model : nil
        phase = model == nil ? .saving : .writing
        let run = UUID()
        runId = run
        let typed = settings.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let idea = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        let language = language
        task = Task {
            await buildTask?.value
            guard runId == run, !Task.isCancelled, let landscape = result else { return }
            var texts = Self.tableTexts(for: landscape, typed: typed, code: language.id)
            let shared = origin?.sharedVillages ?? 0
            var isNamed = !typed.isEmpty
            if let model, landscape.settlements.count > shared {
                let request = Self.writerRequest(for: landscape, typed: typed, idea: idea, language: language, model: model, shared: shared)
                do {
                    let written = try await write(request)
                    texts = texts.applying(written, typed: typed)
                    isNamed = true
                } catch is CancellationError {
                    return
                } catch {
                    texts.unwritten = request.spots.count
                    texts.failure = error.localizedDescription
                }
                // The answer may arrive after Cancel: nothing is saved then.
                guard runId == run, !Task.isCancelled else { return }
            }
            if case let .area(source) = origin, !source.parentName.isEmpty {
                // The writer often gives a closer map the name it gave the wider one: the two could not be told apart.
                if !isNamed || (typed.isEmpty && texts.title.localizedCaseInsensitiveCompare(source.parentName) == .orderedSame) {
                    texts.title = Self.closerName(
                        of: source.parentName, place: texts.places[shared + 1]?.name, scale: landscape.settings.scale, code: language.id
                    )
                }
            }
            phase = .saving
            let made = MapLandscapeSave(
                landscape: landscape, name: texts.title, description: texts.summary, places: texts.places, languageCode: language.id
            )
            if let mapId = await save(made) {
                unwrittenPlaces = texts.unwritten
                writerFailure = texts.failure
                phase = .finished(mapId)
            } else {
                phase = .failed
            }
            task = nil
        }
    }

    /// Stops writing and goes back to the questions.
    func cancelWriting() {
        guard phase == .writing else { return }
        runId = UUID()
        task?.cancel()
        task = nil
        phase = .asking
    }

    func acknowledgeUnwrittenPlaces() {
        unwrittenPlaces = 0
        writerFailure = nil
    }

    func dismissResult() {
        acknowledgeUnwrittenPlaces()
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
