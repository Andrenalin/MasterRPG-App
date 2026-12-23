// @copyright André Trettin

#if !os(tvOS)
import CoreRPG
import Foundation
import FoundationModels
import os.log

/// The availability check and error mapping the summary analyzers share (PDF, table, character),
/// so a fix lands in one place. See CODE_AUDIT_29 §9.1.
enum AnalyzerRunner {
    /// Throws `modelUnavailable` unless the on-device model can run.
    static func requireModel() throws {
        guard SystemLanguageModel.default.availability == .available else {
            throw PdfSummaryAnalysisError.modelUnavailable
        }
    }

    /// The same, and throws the "language not supported" message when the model does not write `outputLanguage` (its
    /// English name), so a long read does not end in that error. A name that is not offered passes.
    static func requireModel(outputLanguage: String, subject: FoundationModelsErrorHandler.Subject) throws {
        try requireModel()
        guard let language = OutputLanguage.named(outputLanguage),
              !SystemLanguageModel.default.supportsLocale(language.locale) else { return }
        throw PdfSummaryAnalysisError.generationFailed(
            FoundationModelsErrorHandler.message(for: .unsupportedLanguageOrLocale, subject: subject) ?? outputLanguage
        )
    }

    /// One structured answer of a fresh session, streamed: every snapshot is reported, the last one is returned (`nil`
    /// when the model sent none).
    static func streamed<Content: Generable>(
        instructions: String,
        prompt: String,
        generating type: Content.Type,
        options: GenerationOptions = GenerationOptions(),
        onSnapshot: (Content.PartiallyGenerated) async -> Void
    ) async throws -> Content.PartiallyGenerated? {
        let session = LanguageModelSession(instructions: instructions)
        var latest: Content.PartiallyGenerated?
        for try await snapshot in session.streamResponse(to: prompt, generating: type, options: options) {
            latest = snapshot.content
            await onSnapshot(snapshot.content)
        }
        return latest
    }

    /// Runs `body` with `characters` of input, and once more with half of them when the request did not fit the model's
    /// context window: a text with a detailed table of contents fills it while the answer is written.
    static func retryingWithLessInput<Result>(
        characters: Int,
        _ body: (Int) async throws -> Result
    ) async throws -> Result {
        do {
            return try await body(characters)
        } catch where !Task.isCancelled && ConversationEngine.isContextOverflow(error) {
            Logger.generatorRPG.notice("Model input did not fit, trying once more with half of it")
            return try await body(max(1, characters / 2))
        }
    }

    /// Runs `body`, keeps a cancellation a cancellation and turns every model error into one
    /// `generationFailed` message for `subject`.
    /// - Parameter retriesGuardrailOnce: run `body` a second time when the first run fails with a
    ///   guardrail violation. The on-device guardrail rejects the same harmless text in some runs
    ///   and not in others (PDF tag evaluation: 2 of 5 runs of a gothic horror scenario), so one
    ///   retry turns most of those errors into a result. `body` must start its own session.
    static func run<Result>(
        subject: FoundationModelsErrorHandler.Subject,
        retriesGuardrailOnce: Bool = false,
        _ body: () async throws -> Result
    ) async throws -> Result {
        do {
            return try await retryingOnce(
                when: { retriesGuardrailOnce && FoundationModelsErrorHandler.Kind($0) == .guardrailViolation },
                body
            )
        } catch is CancellationError {
            // A cancelled analysis stays a cancellation; it is not a "generation failed" message.
            // See CODE_AUDIT_26 §5.114.
            throw CancellationError()
        } catch let error as PdfSummaryAnalysisError {
            throw error
        } catch {
            throw PdfSummaryAnalysisError.generationFailed(FoundationModelsErrorHandler.message(for: error, subject: subject))
        }
    }

    /// Runs `body`, and once more when its error passes `shouldRetry`; the second error is thrown.
    /// A cancellation is never retried.
    static func retryingOnce<Result>(
        when shouldRetry: (any Error) -> Bool,
        _ body: () async throws -> Result
    ) async throws -> Result {
        do {
            return try await body()
        } catch {
            guard !(error is CancellationError), !Task.isCancelled, shouldRetry(error) else {
                throw error
            }
            Logger.generatorRPG.notice("Model run failed with a retryable error, trying once more")
            return try await body()
        }
    }
}

#endif
