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
    private(set) var result: MapGeneratorResult
    private(set) var layout: RoomScanLayout

    private let save: @MainActor (MapGeneratorResult) async -> UUID?
    private var task: Task<Void, Never>?

    /// - Parameter save: saves the place as a map and gives its id; `nil` when the map could not be saved.
    init(save: @escaping @MainActor (MapGeneratorResult) async -> UUID?) {
        self.save = save
        let first = MapGeneratorBuilder.generate(MapGeneratorSettings())
        result = first
        layout = RoomScanLayout(plan: first.plan, pixelsPerMeter: first.pixelsPerMeter)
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

    /// The purposes the chosen structure can be built as.
    var purposes: [MapGeneratorPurpose] {
        MapGeneratorPurpose.purposes(for: settings.structure)
    }

    // MARK: - Questions

    func begin() {
        guard phase == .idle else { return }
        settings.seed = Self.newSeed()
        settingsChanged()
        phase = .asking
    }

    /// Makes the answers consistent and draws the place again.
    func settingsChanged() {
        let fixed = consistent(settings)
        if fixed != settings { settings = fixed }
        result = MapGeneratorBuilder.generate(fixed)
        layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
    }

    /// The same answers, with a purpose the structure can be built as and a number of floors that fits. The idea is left as
    /// typed, so that its spaces are not eaten while the game master writes.
    private func consistent(_ settings: MapGeneratorSettings) -> MapGeneratorSettings {
        var fixed = settings
        if !fixed.purpose.structures.contains(fixed.structure) {
            fixed.purpose = MapGeneratorPurpose.purposes(for: fixed.structure).first ?? .caverns
        }
        fixed.roomCount = min(max(fixed.roomCount, MapGeneratorSettings.roomCountRange.lowerBound), MapGeneratorSettings.roomCountRange.upperBound)
        fixed.floors = min(max(fixed.floors, 1), fixed.maximumFloors)
        fixed.hasCellar = fixed.hasCellar && fixed.canHaveCellar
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
        let generated = result
        let useWriter = usesWriter && Self.isWriterAvailable
        phase = useWriter ? .writing : .saving
        task = Task {
            var final = generated
            if useWriter {
                let request = generated.writerRequest(language: language.englishName)
                // The writer only throws when it is cancelled; then the questions are open again and nothing is saved.
                guard let written = try? await MapRoomWriter().write(request) else { return }
                final = generated.applying(written)
            }
            await saveResult(final)
        }
    }

    private func saveResult(_ result: MapGeneratorResult) async {
        phase = .saving
        if let mapId = await save(result) {
            phase = .finished(mapId)
        } else {
            phase = .failed
        }
        task = nil
    }

    /// Stops writing and goes back to the questions.
    func cancelWriting() {
        guard phase == .writing else { return }
        task?.cancel()
        task = nil
        phase = .asking
    }

    func dismissResult() {
        phase = .idle
    }
}

#endif
