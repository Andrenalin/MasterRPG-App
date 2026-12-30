// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import Observation

/// "Generate Village or City": the questions, a live picture of the place they describe, and the steps from "Create" to the
/// saved map.
@MainActor @Observable
final class MapSettlementModel {
    static let choiceId = "settlement"

    enum Phase: Equatable {
        case idle
        /// The questions are open.
        case asking
        /// The model names the places.
        case writing
        case saving
        case finished(UUID)
        case failed
    }

    private(set) var phase: Phase = .idle
    var settings = MapSettlementSettings()
    var writer = MapWriterChoice.preferred
    /// The language of the names and descriptions; the app's language until another is picked.
    var language = OutputLanguage.forCurrentLocale()
    /// The place of the preview; `nil` until the first one is built.
    private(set) var result: MapSettlement?
    private(set) var preview: CGImage?
    /// How many places of the saved map the writer could not describe; the map opens once the game master has read it.
    private(set) var unwrittenPlaces = 0
    private(set) var writerFailure: String?

    private let save: @MainActor (MapSettlement, MapPlaceTexts, String) async -> UUID?
    private let write: @Sendable (MapPlaceWriterRequest) async throws -> MapPlaceWriterResult
    /// "Create": writing and saving.
    private(set) var task: Task<Void, Never>?
    private var runId = UUID()
    private var buildTask: Task<Void, Never>?
    /// The answers the preview was built from, without what the layout does not depend on.
    private var builtSettings: MapSettlementSettings?

    /// The longer side of the preview picture, in pixels.
    private static let previewSide = 900.0

    /// - Parameter save: saves the place with its texts in a language ("de") as a map and gives its id; `nil` when that failed.
    init(
        save: @escaping @MainActor (MapSettlement, MapPlaceTexts, String) async -> UUID?,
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

    /// The map to open now: the saved one, once there is nothing left to tell about it.
    var mapIdToOpen: UUID? {
        guard case let .finished(mapId) = phase, unwrittenPlaces == 0 else { return nil }
        return mapId
    }

    func begin() {
        guard phase == .idle else { return }
        settings.seed = Self.newSeed()
        settings.name = ""
        phase = .asking
        settingsChanged()
    }

    /// The questions for a village of a landscape, answered as far as the landscape says.
    func begin(settings: MapSettlementSettings, language: OutputLanguage) {
        guard phase == .idle else { return }
        self.settings = settings
        self.settings.seed = Self.newSeed()
        self.language = language
        builtSettings = nil
        phase = .asking
        settingsChanged()
    }

    /// Builds the place and its picture again, off the main actor. The name and the idea build nothing.
    func settingsChanged() {
        // A period that does not have the chosen layout shows the winding one as picked.
        if settings.layout != settings.streetLayout { settings.layout = settings.streetLayout }
        var key = settings
        key.name = ""
        key.idea = ""
        guard key != builtSettings else { return }
        builtSettings = key
        buildTask?.cancel()
        buildTask = Task { [weak self] in
            let made = await Self.build(key, previewSide: Self.previewSide)
            // A newer answer is being built: this one is already old.
            guard !Task.isCancelled else { return }
            self?.result = made.place
            self?.preview = made.picture
        }
    }

    /// Waits for the preview of the latest answers.
    func waitForPreview() async {
        await buildTask?.value
    }

    @concurrent
    nonisolated private static func build(
        _ settings: MapSettlementSettings, previewSide: Double
    ) async -> (place: MapSettlement, picture: CGImage?) {
        let place = MapSettlementBuilder.build(settings, stopsWhenCancelled: true)
        // A newer answer has cancelled this one: nothing is drawn for it.
        guard !Task.isCancelled else { return (place, nil) }
        let scale = previewSide / max(place.canvas.width, place.canvas.height)
        let tiles = await MapSettlementRenderer.tiles(for: place)
        guard !Task.isCancelled else { return (place, nil) }
        return (place, MapSettlementRenderer.image(of: place, scale: scale, tiles: tiles))
    }

    /// Another arrangement of the same answers.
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

    /// The words of the generator's own tables for a place, in the language of `code`.
    static func tableTexts(for place: MapSettlement, typed: String, code: String?) -> MapPlaceTexts {
        MapGeneratorLanguage.with(code: code) {
            var tables = MapSettlementTexts(period: place.settings.period, seed: place.settings.seed)
            let ownTitle = tables.settlementName()
            var places: [Int: MapPlaceWords] = [:]
            for item in place.places { places[item.number] = tables.words(for: item.kind) }
            let kind = MapGeneratorLanguage.string(place.settings.kind.title)
            let count = place.places.count
            return MapPlaceTexts(
                title: typed.isEmpty ? ownTitle : typed,
                summary: MapGeneratorLanguage.text("\(kind) with \(count) important places."),
                places: places
            )
        }
    }

    /// What the model is asked about the place.
    static func writerRequest(
        for place: MapSettlement, typed: String, idea: String, language: OutputLanguage, model: AdventureWriterModel
    ) -> MapPlaceWriterRequest {
        MapPlaceWriterRequest(
            place: place.settings.kind.rawValue, setting: place.settings.period.englishName, idea: idea, name: typed,
            language: language.englishName,
            spots: place.places.map { MapPlaceWriterRequest.Spot(number: $0.number, kind: $0.kind.englishName) },
            model: model
        )
    }

    /// Writes the texts, then saves the map.
    func create() {
        guard phase == .asking else { return }
        let model = writer.model
        phase = model == nil ? .saving : .writing
        let run = UUID()
        runId = run
        let typed = settings.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let idea = settings.idea.trimmingCharacters(in: .whitespacesAndNewlines)
        let language = language
        task = Task {
            await buildTask?.value
            guard runId == run, !Task.isCancelled, let place = result else { return }
            var texts = Self.tableTexts(for: place, typed: typed, code: language.id)
            if let model {
                let request = Self.writerRequest(for: place, typed: typed, idea: idea, language: language, model: model)
                do {
                    texts = texts.applying(try await write(request), typed: typed).withoutSquareHost(of: place)
                } catch is CancellationError {
                    return
                } catch {
                    texts.unwritten = request.spots.count
                    texts.failure = error.localizedDescription
                }
                // The answer may arrive after Cancel: nothing is saved then.
                guard runId == run, !Task.isCancelled else { return }
            }
            phase = .saving
            if let mapId = await save(place, texts, language.id) {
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

    /// The place and its picture are large: they are not kept once the questions are closed.
    private func clearPreview() {
        builtSettings = nil
        result = nil
        preview = nil
    }
}

extension MapPlaceTexts {
    /// The market square and a park have a name and a description, but nobody runs them: a model names someone anyway.
    func withoutSquareHost(of place: MapSettlement) -> MapPlaceTexts {
        var result = self
        for item in place.places where item.kind == .marketSquare || item.kind == .park {
            result.places[item.number]?.host = ""
            result.places[item.number]?.people = ""
        }
        return result
    }
}

#endif
