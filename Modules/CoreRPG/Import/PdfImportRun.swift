// @copyright André Trettin

import Foundation
import Observation

/// One run of a "from PDF" import: its identity, its task and what it saved. Every import follows the same rules:
/// - a run that was cancelled never changes the one that follows it;
/// - a Cancel before the save abandons the run, and nothing is left behind;
/// - once the save has begun the items are being made: a Cancel lets the save finish and skips what follows it;
/// - once saved, a Cancel ends the run at once with what was saved.
@MainActor @Observable
public final class PdfImportRun<Outcome> {
    public enum Result {
        /// The items were saved. What followed the save may have been cut short.
        case finished(Outcome)
        /// The run failed before anything was saved.
        case failed(any Error)
        /// The run was abandoned before anything was saved.
        case cancelled
    }

    /// The save step is running.
    public private(set) var isSaving = false
    /// Cancel was asked for while saving: the run ends when the save has.
    public private(set) var isStopping = false

    @ObservationIgnored private var id = UUID()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var saved: Outcome?
    @ObservationIgnored private var onEnd: (@MainActor (Result) -> Void)?
    @ObservationIgnored private var cancelsSave = false

    public init() {}

    /// The current run. A report that carries another id is late and must be ignored.
    public var runId: UUID { id }

    public func isCurrent(_ runId: UUID) -> Bool { id == runId }

    /// The save has begun: what the run makes can no longer be abandoned.
    public var hasBegunSaving: Bool { isSaving || saved != nil }

    /// Starts a run. A run that is still going is abandoned.
    /// - Parameter cancelsSave: a Cancel during the save cancels the task too. For a save that goes on with what it can stop
    ///   (the descriptions) and still gives its outcome.
    /// - Parameter operation: the run. It takes the id of the run, saves with `save` and goes on with `afterSave`.
    /// - Parameter onEnd: how the run ended. Not called for a run that was abandoned by `abandon` or a newer `start`.
    public func start(
        cancelsSave: Bool = false,
        _ operation: @escaping @MainActor (UUID) async throws -> Void,
        onEnd: @escaping @MainActor (Result) -> Void
    ) {
        abandon()
        self.cancelsSave = cancelsSave
        self.onEnd = onEnd
        let runId = id
        task = Task { [weak self] in
            do {
                try await operation(runId)
                self?.end(runId, failure: nil)
            } catch {
                self?.end(runId, failure: error)
            }
        }
    }

    /// The step that makes the items. `nil` from it means that nothing could be saved.
    /// - Throws: `CancellationError` when the run was cancelled before the save began, or is no longer the current one.
    public func save(_ runId: UUID, _ step: @MainActor () async -> Outcome?) async throws -> Outcome? {
        guard isCurrent(runId) else { throw CancellationError() }
        try Task.checkCancellation()
        isSaving = true
        let outcome = await step()
        // Abandoned meanwhile: the state belongs to the run that follows.
        guard isCurrent(runId) else { throw CancellationError() }
        isSaving = false
        saved = outcome
        return outcome
    }

    /// What follows the save (bookmarks, descriptions): skipped when the run was cancelled.
    public func afterSave(_ runId: UUID, _ step: @MainActor () async -> Void) async {
        guard isCurrent(runId), !isStopping, !Task.isCancelled else { return }
        await step()
    }

    /// Cancel: before the save the run ends with nothing; during the save it goes on to the end of the save; after it the run
    /// ends at once with what was saved.
    public func cancel() {
        guard onEnd != nil else { return }
        if isSaving {
            isStopping = true
            if cancelsSave { task?.cancel() }
            return
        }
        let result: Result = saved.map { .finished($0) } ?? .cancelled
        let report = onEnd
        abandon()
        report?(result)
    }

    /// Drops the run without a result (the screen of the flow closes).
    public func abandon() {
        task?.cancel()
        task = nil
        id = UUID()
        saved = nil
        isSaving = false
        isStopping = false
        onEnd = nil
    }

    private func end(_ runId: UUID, failure: (any Error)?) {
        guard isCurrent(runId), let report = onEnd else { return }
        let result: Result
        if let saved {
            result = .finished(saved)
        } else if let failure, !(failure is CancellationError) {
            result = .failed(failure)
        } else {
            result = .cancelled
        }
        // The id stays: the run ended by itself, and nothing follows it yet.
        task = nil
        onEnd = nil
        saved = nil
        isSaving = false
        isStopping = false
        report(result)
    }
}
