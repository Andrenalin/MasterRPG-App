// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// A generator session model that drives one `ConversationEngine`. `GeneratorSessionModel` is the only conformer
/// since the unused adventure chat copy was removed. See CODE_AUDIT_19 §9.16, CODE_AUDIT_21 §9.1.
@MainActor
protocol ConversationSessionModel: AnyObject {
    var conversationEngine: ConversationEngine { get }

    /// The item this session's conversation currently belongs to — used by
    /// `GeneratorRootModel.generatorController(for:itemId:)` to clear the transcript when the
    /// target item changes within the same module.
    var lastItemId: UUID? { get set }
    var isLoading: Bool { get set }
    var responseErrorContent: String { get set }
    var showError: Bool { get set }
    /// The running generation and extraction, kept so they can be cancelled.
    var currentTask: Task<Void, Never>? { get set }
    var currentExtractionTask: Task<Void, Never>? { get set }
}

extension ConversationSessionModel {
    func dismissError() {
        showError = false
    }

    func cancel() {
        currentTask?.cancel()
        currentTask = nil
        // Cancelling the wrapper `Task` alone doesn't stop the underlying FoundationModels
        // stream — without this, a superseded/abandoned generation keeps running in the
        // background, burning CPU/battery and still writing into `rootModel` after the UI has
        // moved on. See CODE_AUDIT §5.6.
        conversationEngine.cancelActiveResponse()
    }

    func cancelExtraction() {
        currentExtractionTask?.cancel()
        currentExtractionTask = nil
    }
}

#endif
