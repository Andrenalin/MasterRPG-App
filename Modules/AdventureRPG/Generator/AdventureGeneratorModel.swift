// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import Foundation
import GeneratorRPG
import Observation
import TableRPG

/// The steps of "New Adventure from Generator". The default steps use the real modules (see
/// `AdventureRootModel.generatorSteps`); tests replace them.
struct AdventureGeneratorSteps {
    /// The models this device can write with.
    var availableModels: @MainActor () -> [AdventureWriterModel]
    /// The Character folders the creatures can come from.
    var folders: @MainActor () -> [CharacterFolderChoice]
    /// The Table folders a Solo Game can take loot from.
    var tableFolders: @MainActor () -> [TableFolderChoice] = { [] }
    var outline: @MainActor (AdventureOutlineRequest) async throws -> AdventureOutline
    /// A new place for the location at an index of the outline; `nil` when the model gave nothing usable.
    var rewrite: @MainActor (Int, AdventureOutline, AdventureOutlineRequest) async throws -> AdventureOutline.Location?
    /// Makes everything and gives the new Adventure, with what of it is missing.
    var build: @MainActor (AdventureOutline, AdventureGeneratorSettings, @escaping AdventureGeneratorProgressHandler) async throws -> AdventureGeneratorOutcome?
    /// The Rules new people can be made with.
    var characterRules: @MainActor () -> (creation: [CharacterCreationRuleChoice], levelUp: [CharacterCreationRuleChoice]) = { ([], []) }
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
    private(set) var tableFolders: [TableFolderChoice] = []
    private(set) var creationRules: [CharacterCreationRuleChoice] = []
    private(set) var levelUpRules: [CharacterCreationRuleChoice] = []
    /// The location being written again, by index.
    private(set) var rewritingIndex: Int?
    /// Why the last run failed, when the model said why.
    private(set) var failureReason: String?
    /// A place could not be written again.
    var rewriteFailed = false
    /// What of the finished Adventure the model did not write; the flow goes on once the game master has read it.
    private(set) var missingParts: String?

    private let steps: AdventureGeneratorSteps
    private var task: Task<Void, Never>?
    private var rewriteTask: Task<Void, Never>?
    /// The outline run or build that counts: an older one that still returns changes nothing.
    private var runId = UUID()
    /// The outline as the model wrote it, to tell whether the game master changed it.
    private var writtenOutline: AdventureOutline?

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

    /// Whether any screen of the flow is up. A failure is told on the screen it happened on.
    var isActive: Bool {
        switch phase {
        case .idle, .finished: false
        default: true
        }
    }

    /// Whether the outline has changes of the game master that dropping it would lose.
    var hasOutlineEdits: Bool {
        outline != nil && outline != writtenOutline
    }

    /// Whether the outline (not the questions) is the screen: while it is open and while the places are made.
    var showsOutline: Bool {
        switch phase {
        case .reviewing, .building, .finished: true
        case .failed(.build): true
        default: false
        }
    }

    var canCreateOutline: Bool {
        !isBusy && availableModels.contains(settings.model)
    }

    /// Whether the outline can be made: the title and every place name the Adventure, its folders and its Maps, so the game
    /// master must not have cleared one.
    var canCreate: Bool {
        guard !isBusy, rewritingIndex == nil, let outline, !outline.locations.isEmpty else { return false }
        return ([outline.title] + outline.locations.map(\.name)).allSatisfy { !$0.allSatisfy(\.isWhitespace) }
    }

    var outlineRequest: AdventureOutlineRequest {
        settings.outlineRequest(language: settings.language.englishName)
    }

    // MARK: - Questions

    /// Opens the questions. `coMaster` makes it a Co-Master game: the hours and the party replace the places and their size.
    func begin(coMaster: CoMasterSettings? = nil) {
        guard phase == .idle else { return }
        settings.coMaster = coMaster
        availableModels = steps.availableModels()
        folders = steps.folders()
        tableFolders = coMaster == nil ? [] : steps.tableFolders()
        (creationRules, levelUpRules) = steps.characterRules()
        // A Rule that is gone since the last adventure is not kept chosen.
        if !creationRules.contains(where: { $0.id == settings.creationRuleId }) { settings.creationRuleId = nil }
        keepLevelUpRuleOfSystem()
        if !availableModels.contains(settings.model), let first = availableModels.first { settings.model = first }
        settings.seed = Self.newSeed()
        outline = nil
        writtenOutline = nil
        missingParts = nil
        phase = .asking
    }

    /// The level-up Rules of the system of the chosen creation Rule.
    var systemLevelUpRules: [CharacterCreationRuleChoice] {
        levelUpRules.ofSystem(of: creationRules.first { $0.id == settings.creationRuleId })
    }

    func chooseCreationRule(_ id: UUID?) {
        settings.creationRuleId = id
        keepLevelUpRuleOfSystem()
    }

    private func keepLevelUpRuleOfSystem() {
        if !systemLevelUpRules.contains(where: { $0.id == settings.levelUpRuleId }) { settings.levelUpRuleId = nil }
    }

    func cancelAsking() {
        guard phase == .asking else { return }
        cancelRewriting()
        phase = .idle
    }

    /// From the questions back to the outline that was written.
    func returnToOutline() {
        guard phase == .asking, outline != nil else { return }
        phase = .reviewing
    }

    private static func newSeed() -> UInt64 {
        UInt64.random(in: 1...UInt64(Int32.max))
    }

    func toggleFolder(_ id: UUID) {
        if settings.folderIds.contains(id) { settings.folderIds.remove(id) } else { settings.folderIds.insert(id) }
    }

    func toggleTableFolder(_ id: UUID) {
        if settings.tableFolderIds.contains(id) { settings.tableFolderIds.remove(id) } else { settings.tableFolderIds.insert(id) }
    }

    // MARK: - Outline

    /// Has the chosen model write the outline.
    func createOutline() {
        guard phase == .asking || phase == .reviewing, canCreateOutline else { return }
        cancelRewriting()
        let request = outlineRequest
        phase = .outlining
        failureReason = nil
        let id = UUID()
        runId = id
        task = Task {
            do {
                let written = try await steps.outline(request)
                guard runId == id else { return }
                outline = written
                writtenOutline = written
                phase = .reviewing
            } catch is CancellationError {
                guard runId == id else { return }
                phase = outline == nil ? .asking : .reviewing
            } catch {
                guard runId == id else { return }
                failureReason = (error as? AdventureWriterFailure)?.errorDescription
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
        cancelRewriting()
        phase = .asking
    }

    /// Has the model write the place at `index` again, in the same story.
    func rewriteLocation(at index: Int) {
        guard phase == .reviewing, rewritingIndex == nil, let current = outline, current.locations.indices.contains(index) else { return }
        let request = outlineRequest
        rewritingIndex = index
        rewriteTask = Task {
            var rewritten: AdventureOutline.Location?
            do {
                rewritten = try await steps.rewrite(index, current, request)
            } catch {
                rewritten = nil
            }
            // Cancelled: the handle and the spinner belong to whatever came after.
            guard !Task.isCancelled else { return }
            rewritingIndex = nil
            rewriteTask = nil
            guard let location = rewritten else {
                rewriteFailed = true
                return
            }
            // The place may have moved or gone meanwhile.
            guard var latest = outline, let place = latest.locations.firstIndex(where: { $0.id == current.locations[index].id }) else { return }
            var replacement = location
            replacement.id = current.locations[index].id
            latest.locations[place] = replacement
            outline = latest
        }
    }

    private func cancelRewriting() {
        rewriteTask?.cancel()
        rewriteTask = nil
        rewritingIndex = nil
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
        guard phase == .reviewing, canCreate, let outline else { return }
        let settings = settings
        phase = .building(AdventureGeneratorProgress(step: .placing(outline.locations[0].name), completed: 0, total: outline.locations.count))
        failureReason = nil
        let runId = UUID()
        self.runId = runId
        task = Task {
            do {
                let outcome = try await steps.build(outline, settings) { progress in
                    guard self.runId == runId, case .building = self.phase else { return }
                    self.phase = .building(progress)
                }
                guard self.runId == runId else { return }
                missingParts = outcome?.missingParts
                phase = outcome.map { .finished($0.adventureId) } ?? .failed(.build)
            } catch is CancellationError {
                guard self.runId == runId else { return }
                phase = .reviewing
            } catch {
                guard self.runId == runId else { return }
                failureReason = (error as? AdventureWriterFailure)?.errorDescription
                phase = .failed(.build)
            }
            task = nil
        }
    }

    /// The game master has read what is missing; the Adventure opens.
    func acknowledgeMissingParts() {
        missingParts = nil
    }

    /// Stops the build and goes back to the outline. Nothing of it stays.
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
        case .asking, .reviewing:
            cancelRewriting()
            phase = .idle
        default: break
        }
    }

    func dismissResult() {
        phase = .idle
    }
}

#endif
