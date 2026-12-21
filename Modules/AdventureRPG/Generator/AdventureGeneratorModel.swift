// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import Foundation
import GeneratorRPG
import Observation

/// The steps of "New Adventure from Generator". The default steps use the real modules (see
/// `AdventureRootModel.generatorSteps`); tests replace them.
struct AdventureGeneratorSteps {
    /// The models this device can write with.
    var availableModels: @MainActor () -> [AdventureWriterModel]
    /// The Character folders the creatures can come from.
    var folders: @MainActor () -> [CharacterFolderChoice]
    var outline: @MainActor (AdventureOutlineRequest) async throws -> AdventureOutline
    /// A new place for the location at an index of the outline; `nil` when the model gave nothing usable.
    var rewrite: @MainActor (Int, AdventureOutline, AdventureOutlineRequest) async throws -> AdventureOutline.Location?
    /// Makes everything and gives the id of the new Adventure.
    var build: @MainActor (AdventureOutline, AdventureGeneratorSettings, @escaping AdventureGeneratorProgressHandler) async throws -> UUID?
}

/// "New Adventure from Generator": the questions, the outline for the game master to correct, and the steps to the saved
/// Adventure.
@MainActor @Observable
final class AdventureGeneratorModel {
    static let choiceId = "generate"

    enum Phase: Equatable {
        case idle
        /// The questions are open.
        case asking
        /// The model writes the outline.
        case outlining
        /// The outline is open for the game master to correct.
        case reviewing
        case building(AdventureGeneratorProgress)
        case finished(UUID)
        case failed(Failure)
    }

    enum Failure: Equatable {
        /// The model gave no usable outline, or is not available any more.
        case outline
        /// The places could not be made or saved.
        case build
    }

    private(set) var phase: Phase = .idle
    var settings = AdventureGeneratorSettings()
    var outline: AdventureOutline?
    private(set) var availableModels: [AdventureWriterModel] = []
    private(set) var folders: [CharacterFolderChoice] = []
    /// The location being written again, by index.
    private(set) var rewritingIndex: Int?

    private let steps: AdventureGeneratorSteps
    private var task: Task<Void, Never>?

    init(steps: AdventureGeneratorSteps) {
        self.steps = steps
    }

    /// Whether any model can write an adventure on this device.
    var isWriterAvailable: Bool {
        !steps.availableModels().isEmpty
    }

    var isBusy: Bool {
        switch phase {
        case .outlining, .building: true
        default: false
        }
    }

    /// Whether any screen of the flow is up.
    var isActive: Bool {
        switch phase {
        case .idle, .finished, .failed: false
        default: true
        }
    }

    /// Whether the outline (not the questions) is the screen: while it is open and while the places are made.
    var showsOutline: Bool {
        switch phase {
        case .reviewing, .building: true
        case .failed(.build): true
        default: false
        }
    }

    var canCreateOutline: Bool {
        !isBusy && availableModels.contains(settings.model)
    }

    var outlineRequest: AdventureOutlineRequest {
        settings.outlineRequest(language: OutputLanguage.forCurrentLocale().englishName)
    }

    // MARK: - Questions

    /// Opens the questions. `coMaster` makes it a Co-Master game: the hours and the party replace the places and their size.
    func begin(coMaster: CoMasterSettings? = nil) {
        guard phase == .idle else { return }
        settings.coMaster = coMaster
        availableModels = steps.availableModels()
        folders = steps.folders()
        if !availableModels.contains(settings.model), let first = availableModels.first { settings.model = first }
        settings.seed = Self.newSeed()
        outline = nil
        phase = .asking
    }

    func cancelAsking() {
        guard phase == .asking else { return }
        phase = .idle
    }

    private static func newSeed() -> UInt64 {
        UInt64.random(in: 1...UInt64(Int32.max))
    }

    func toggleFolder(_ id: UUID) {
        if settings.folderIds.contains(id) { settings.folderIds.remove(id) } else { settings.folderIds.insert(id) }
    }

    // MARK: - Outline

    /// Has the chosen model write the outline.
    func createOutline() {
        guard phase == .asking || phase == .reviewing, canCreateOutline else { return }
        let request = outlineRequest
        phase = .outlining
        task = Task {
            do {
                outline = try await steps.outline(request)
                phase = .reviewing
            } catch is CancellationError {
                phase = outline == nil ? .asking : .reviewing
            } catch {
                phase = .failed(.outline)
            }
            task = nil
        }
    }

    /// Stops writing the outline.
    func cancelOutlining() {
        guard phase == .outlining else { return }
        task?.cancel()
    }

    /// Goes back from the outline to the questions.
    func backToQuestions() {
        guard phase == .reviewing else { return }
        phase = .asking
    }

    /// Has the model write the place at `index` again, in the same story.
    func rewriteLocation(at index: Int) {
        guard phase == .reviewing, rewritingIndex == nil, let current = outline, current.locations.indices.contains(index) else { return }
        let request = outlineRequest
        rewritingIndex = index
        task = Task {
            defer {
                rewritingIndex = nil
                task = nil
            }
            guard let location = try? await steps.rewrite(index, current, request), var latest = outline,
                  latest.locations.indices.contains(index), latest.locations[index].id == current.locations[index].id else { return }
            var replacement = location
            replacement.id = current.locations[index].id
            latest.locations[index] = replacement
            outline = latest
        }
    }

    /// Takes a place out of the outline. The last place cannot be removed.
    func removeLocation(at index: Int) {
        guard phase == .reviewing, var current = outline, current.locations.count > 1, current.locations.indices.contains(index) else { return }
        current.locations.remove(at: index)
        outline = current
    }

    // MARK: - Building

    /// Makes the maps, the Characters, the Table and the Adventure of the outline.
    func create() {
        guard phase == .reviewing, rewritingIndex == nil, let outline, !outline.locations.isEmpty else { return }
        let settings = settings
        phase = .building(AdventureGeneratorProgress(step: .placing(outline.locations[0].name), completed: 0, total: outline.locations.count))
        task = Task {
            do {
                let id = try await steps.build(outline, settings) { [weak self] progress in
                    guard let self, case .building = self.phase else { return }
                    self.phase = .building(progress)
                }
                phase = id.map { .finished($0) } ?? .failed(.build)
            } catch is CancellationError {
                phase = .reviewing
            } catch {
                phase = .failed(.build)
            }
            task = nil
        }
    }

    /// Stops the build and goes back to the outline. What was saved by then stays; nothing is saved before the places are made.
    func cancelBuilding() {
        guard case .building = phase else { return }
        task?.cancel()
    }

    /// Closes the message of a failure: a failed build goes back to the outline, a failed outline to the questions.
    func dismissFailure() {
        guard case let .failed(failure) = phase else { return }
        phase = failure == .build && outline != nil ? .reviewing : .asking
    }

    /// The sheet was closed by the system (a swipe down, Escape): the questions or the outline are dropped.
    func cancelSheet() {
        switch phase {
        case .asking, .reviewing, .failed: phase = .idle
        default: break
        }
    }

    func dismissResult() {
        phase = .idle
    }
}

#endif
