// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG
import Observation

/// "Generate Map": the questions, a live preview of the place they describe, and the steps from "Create" to the saved map.
@MainActor @Observable
final class MapGeneratorModel {
    static let choiceId = "generate"

    enum Phase: Equatable {
        case idle
        /// The questions are open.
        case asking
        /// The writing model names and describes the rooms.
        case writing
        case saving
        case finished(UUID)
        case failed
    }

    private(set) var phase: Phase = .idle
    var settings = MapGeneratorSettings()
    /// Whether the models write the names and descriptions; otherwise the generator's own tables do.
    var usesWriter = true
    /// The language the writer uses for the names and descriptions; the app's language until another is picked.
    var language = OutputLanguage.forCurrentLocale()
    /// The story of the house of a village the place is opened from; empty for a place from the Map list.
    private(set) var story = ""
    /// The name that house has already, which the place takes.
    private(set) var title = ""
    /// The place of the preview; `nil` until the first one is built.
    private(set) var result: MapGeneratorResult?
    private(set) var layout: RoomScanLayout?
    /// How many rooms of the saved map the writer could not describe; the map opens once the game master has read it.
    private(set) var unwrittenRooms = 0
    /// What the writer's first failed request said.
    private(set) var writerFailure: String?

    private let save: @MainActor (MapGeneratorResult) async -> UUID?
    private let write: @Sendable (MapRoomWriterRequest) async throws -> MapRoomWriterResult
    private let isWriterReady: @MainActor () -> Bool
    /// "Create": writing and saving.
    private(set) var task: Task<Void, Never>?
    private var runId = UUID()
    private var buildTask: Task<Void, Never>?
    /// The answers the preview was built from, without what the layout does not depend on.
    private var builtSettings: MapGeneratorSettings?

    /// - Parameter save: saves the place as a map and gives its id; `nil` when the map could not be saved.
    init(
        save: @escaping @MainActor (MapGeneratorResult) async -> UUID?,
        write: @escaping @Sendable (MapRoomWriterRequest) async throws -> MapRoomWriterResult = { try await MapRoomWriter().write($0) },
        isWriterReady: @escaping @MainActor () -> Bool = { MapRoomWriter.isAvailable }
    ) {
        self.save = save
        self.write = write
        self.isWriterReady = isWriterReady
    }

    /// Whether an on-device or Private Cloud Compute model can write the texts.
    static var isWriterAvailable: Bool {
        MapRoomWriter.isAvailable
    }

    var isBusy: Bool {
        phase == .writing || phase == .saving
    }

    var isAsking: Bool {
        phase == .asking || isBusy
    }

    /// The map to open now: the saved one, once there is nothing left to tell about it.
    var mapIdToOpen: UUID? {
        guard case let .finished(mapId) = phase, unwrittenRooms == 0 else { return nil }
        return mapId
    }

    /// The purposes the chosen structure can be built as in the chosen period.
    var purposes: [MapGeneratorPurpose] {
        MapGeneratorPurpose.purposes(for: settings.structure, period: settings.period)
    }

    /// The ways of building the chosen period has.
    var structures: [MapGeneratorStructure] {
        MapGeneratorStructure.structures(in: settings.period)
    }

    // MARK: - Questions

    func begin() {
        guard phase == .idle else { return }
        story = ""
        title = ""
        settings.seed = Self.newSeed()
        phase = .asking
        settingsChanged()
    }

    /// The questions for a house of a village, answered as far as the house says.
    func begin(settings: MapGeneratorSettings, title: String, story: String, language: OutputLanguage) {
        guard phase == .idle else { return }
        self.settings = settings
        self.language = language
        self.story = story
        self.title = title
        self.settings.seed = Self.newSeed()
        phase = .asking
        settingsChanged()
    }

    /// Makes the answers consistent and builds the place again, off the main actor. An answer the layout does not depend
    /// on (the idea) builds nothing.
    func settingsChanged() {
        let fixed = consistent(settings)
        if fixed != settings { settings = fixed }
        var key = fixed
        key.idea = ""
        guard key != builtSettings else { return }
        builtSettings = key
        buildTask?.cancel()
        buildTask = Task { [weak self] in
            let place = await Self.build(key)
            // A newer answer is being built: this one is already old.
            guard !Task.isCancelled else { return }
            self?.result = place.result
            self?.layout = place.layout
        }
    }

    /// Waits for the preview of the latest answers.
    func waitForPreview() async {
        await buildTask?.value
    }

    @concurrent
    nonisolated private static func build(_ settings: MapGeneratorSettings) async -> (result: MapGeneratorResult, layout: RoomScanLayout) {
        let result = MapGeneratorBuilder.generate(settings)
        return (result, RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter))
    }

    /// The same answers, with a purpose the structure can be built as and a number of floors that fits. The idea is left as
    /// typed, so that its spaces are not eaten while the game master writes.
    private func consistent(_ settings: MapGeneratorSettings) -> MapGeneratorSettings {
        var fixed = settings.normalized()
        fixed.idea = settings.idea
        return fixed
    }

    /// A new arrangement of the same answers.
    func shuffle() {
        settings.seed = Self.newSeed()
        settingsChanged()
    }

    private static func newSeed() -> UInt64 {
        UInt64.random(in: 1...UInt64(Int32.max))
    }

    // MARK: - Creating

    func cancelAsking() {
        guard phase == .asking else { return }
        phase = .idle
    }

    /// Writes the texts (when asked for and possible), then saves the map.
    func create() {
        guard phase == .asking else { return }
        let useWriter = usesWriter && isWriterReady()
        phase = useWriter ? .writing : .saving
        let run = UUID()
        runId = run
        task = Task {
            await buildTask?.value
            guard runId == run, !Task.isCancelled, var final = result else { return }
            var missing = 0
            var failure: String?
            if useWriter {
                var request = final.writerRequest(language: language.englishName)
                request.idea = settings.idea.trimmingCharacters(in: .whitespacesAndNewlines)
                request.story = story
                do {
                    let written = try await write(request)
                    final = final.applying(written)
                    missing = written.missing.count
                    failure = written.failure
                } catch is CancellationError {
                    return
                } catch {
                    missing = request.rooms.count
                    failure = error.localizedDescription
                }
                // The answer may arrive after Cancel: nothing is saved then.
                guard runId == run, !Task.isCancelled else { return }
            }
            // A house keeps its name, and its story stays with the map even when no model wrote the rooms.
            if !title.isEmpty { final.title = title }
            if !story.isEmpty { final.summary = final.summary.isEmpty ? story : "\(story)\n\n\(final.summary)" }
            await saveResult(final, missing: missing, failure: failure)
        }
    }

    private func saveResult(_ result: MapGeneratorResult, missing: Int, failure: String?) async {
        phase = .saving
        if let mapId = await save(result) {
            unwrittenRooms = missing
            writerFailure = failure
            phase = .finished(mapId)
        } else {
            phase = .failed
        }
        task = nil
    }

    /// Stops writing and goes back to the questions.
    func cancelWriting() {
        guard phase == .writing else { return }
        runId = UUID()
        task?.cancel()
        task = nil
        phase = .asking
    }

    /// The game master has read which rooms were not written.
    func acknowledgeUnwrittenRooms() {
        unwrittenRooms = 0
        writerFailure = nil
    }

    func dismissResult() {
        acknowledgeUnwrittenRooms()
        phase = .idle
    }
}

#endif
