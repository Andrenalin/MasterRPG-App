// @copyright André Trettin

import Foundation
import FoundationModels

@MainActor
public final class ConversationEngine {
    public private(set) var session: LanguageModelSession
    public private(set) var sessionCount: Int = 1
    public private(set) var maxContextSize: Int
    public private(set) var isSummarizing: Bool = false
    public private(set) var isApplyingWindow: Bool = false

    /// The three calls that need the on-device model. A test replaces them to drive the overflow
    /// recovery, the streaming task and the session reset without Apple Intelligence; the
    /// production engine leaves them `nil`. See CODE_AUDIT_TestGaps §5.8.
    struct ModelHooks {
        var respond: (@MainActor (_ prompt: String) async throws -> String)?
        var streamedContent: (@MainActor (_ prompt: String) -> AsyncThrowingStream<String, any Error>)?
        var summarize: (@MainActor () async throws -> ConversationSummary)?
    }

    var hooks = ModelHooks()

    private var configuration: ConversationConfiguration
    private var model: SystemLanguageModel
    private var activeStreamingTask: Task<String, Error>?
    private var activeStreamingTaskId: UUID?

    init(configuration: ConversationConfiguration) {
        self.configuration = configuration
        self.model = SystemLanguageModel(
            useCase: configuration.modelUseCase.foundationModelsValue,
            guardrails: configuration.guardrails.foundationModelsValue
        )
        // The window of the model itself; the configured size only when it reports none.
        let contextSize = model.contextSize
        self.maxContextSize = contextSize > 0 ? contextSize : configuration.defaultMaxContextSize
        self.session = Self.makeSession(
            model: model,
            tools: configuration.tools,
            instructions: configuration.baseInstructions
        )
    }

    public func setMaxContextSize(_ value: Int) {
        guard value > 0 else { return }
        maxContextSize = value
    }

    func rebuild(
        baseInstructions: String? = nil,
        guardrails: GuardrailsConfiguration? = nil
    ) {
        if let baseInstructions {
            configuration.baseInstructions = baseInstructions
        }
        if let guardrails {
            configuration.guardrails = guardrails
        }

        model = SystemLanguageModel(
            useCase: configuration.modelUseCase.foundationModelsValue,
            guardrails: configuration.guardrails.foundationModelsValue
        )
        resetSession()
    }

    public func cancelActiveResponse() {
        activeStreamingTask?.cancel()
        activeStreamingTask = nil
        activeStreamingTaskId = nil
    }

    public func prewarm() {
        session.prewarm()
    }

    func sendStreamingMessage(
        _ content: String,
        generationOptions: GenerationOptionsConfiguration? = nil,
        onPartialResponse: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> String {
        let prompt = try validatedPrompt(from: content)

        do {
            if await shouldApplyWindow() {
                await applySlidingWindow()
            }

            return try await streamResponse(
                to: prompt,
                generationOptions: generationOptions,
                onPartialResponse: onPartialResponse
            )
        } catch let error where Self.isContextOverflow(error) {
            return try await recoverFromContextOverflow(
                userMessage: prompt,
                generationOptions: generationOptions,
                responseMode: .streaming,
                onPartialResponse: onPartialResponse
            )
        }
    }

    /// Whether `error` says the prompt no longer fits the context window. iOS 27 reports it as
    /// `LanguageModelError.contextSizeExceeded`; the deprecated
    /// `GenerationError.exceededContextWindowSize` is still recognised.
    nonisolated static func isContextOverflow(_ error: any Error) -> Bool {
        #if !os(tvOS)
        if #available(iOS 27, macOS 27, visionOS 27, *),
            let error = error as? LanguageModelError, case .contextSizeExceeded = error {
            return true
        }
        #endif
        if let error = error as? LanguageModelSession.GenerationError, case .exceededContextWindowSize = error {
            return true
        }
        return false
    }

    func sendMessage(
        _ content: String,
        generationOptions: GenerationOptionsConfiguration? = nil
    ) async throws -> String {
        let prompt = try validatedPrompt(from: content)

        do {
            if await shouldApplyWindow() {
                await applySlidingWindow()
            }

            return try await respond(to: prompt, generationOptions: generationOptions)
        } catch let error where Self.isContextOverflow(error) {
            return try await recoverFromContextOverflow(
                userMessage: prompt,
                generationOptions: generationOptions,
                responseMode: .oneShot,
                onPartialResponse: nil
            )
        }
    }

    /// The summary of a conversation, which carries it into a new session after an overflow. Takes the transcript so the
    /// evaluation can summarise one without overflowing a session first.
    func summary(of transcript: Transcript) async throws -> ConversationSummary {
        // Permissive: a summary only rewrites what was already said, and the default guardrails refuse the plans of a
        // game, such as a heist. That mode only works for a text answer, so the summary comes in labelled lines.
        let summarySession = LanguageModelSession(
            model: SystemLanguageModel(
                useCase: configuration.modelUseCase.foundationModelsValue,
                guardrails: .permissiveContentTransformations
            ),
            instructions: Instructions(configuration.summaryInstructions + "\n" + ConversationSummary.layout)
        )

        // The newest part only. This runs because the transcript overflowed the context window;
        // sent whole to the summary session it overflowed that one as well, and the
        // conversation was then dropped instead of summarised. See CODE_AUDIT_21 §5.28.
        let conversationText = FoundationModelInputLimiter.adjustedSuffix(
            ConversationContextBuilder.conversationText(
                from: transcript,
                userLabel: configuration.conversationUserLabel,
                assistantLabel: configuration.conversationAssistantLabel
            ),
            maxCharacters: Self.maximumSummaryInputCharacters
        )
        let summaryPrompt = """
        \(configuration.summaryPromptPreamble)

        \(conversationText)
        """

        return ConversationSummary(answer: try await summarySession.respond(to: Prompt(summaryPrompt)).content)
    }
}

private extension ConversationEngine {
    enum ResponseMode {
        case streaming
        case oneShot
    }

    func validatedPrompt(from content: String) throws -> String {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw FoundationModelCoreError.invalidRequest(
                String(localized: "Missing prompt", bundle: .module)
            )
        }
        return trimmed
    }

    func resetSession() {
        cancelActiveResponse()
        sessionCount = 1
        isSummarizing = false
        isApplyingWindow = false
        session = Self.makeSession(
            model: model,
            tools: configuration.tools,
            instructions: configuration.baseInstructions
        )
    }

    func shouldApplyWindow() async -> Bool {
        guard configuration.enableSlidingWindow, configuration.tools.isEmpty else {
            return false
        }

        return await session.transcript.foundationLabIsApproachingLimit(
            threshold: configuration.windowThreshold,
            maxTokens: maxContextSize,
            using: model
        )
    }

    func applySlidingWindow() async {
        guard configuration.enableSlidingWindow, configuration.tools.isEmpty else {
            return
        }

        isApplyingWindow = true

        let windowEntries = await session.transcript.foundationLabEntriesWithinTokenBudget(
            configuration.targetWindowSize,
            using: model
        )
        let transcript = Transcript(entries: windowEntries)

        session = LanguageModelSession(model: model, transcript: transcript)
        sessionCount += 1

        isApplyingWindow = false
    }

    func streamResponse(
        to prompt: String,
        generationOptions: GenerationOptionsConfiguration?,
        onPartialResponse: (@MainActor @Sendable (String) -> Void)?
    ) async throws -> String {
        activeStreamingTask?.cancel()
        let task = Task<String, Error>(name: "Foundation Response Stream") { @MainActor [weak self] in
            guard let self else {
                throw CancellationError()
            }

            var latest = ""
            if let streamedContent = self.hooks.streamedContent {
                for try await content in streamedContent(prompt) {
                    latest = content
                    onPartialResponse?(content)
                }
            } else if let generationOptions {
                for try await snapshot in self.session.streamResponse(
                    to: Prompt(prompt),
                    options: generationOptions.foundationModelsValue
                ) {
                    latest = snapshot.content
                    onPartialResponse?(snapshot.content)
                }
            } else {
                for try await snapshot in self.session.streamResponse(to: Prompt(prompt)) {
                    latest = snapshot.content
                    onPartialResponse?(snapshot.content)
                }
            }
            return latest.isEmpty ? self.latestResponseText() : latest
        }

        let taskId = UUID()
        activeStreamingTask = task
        activeStreamingTaskId = taskId
        defer {
            // Only clear the handle if a newer call has not already replaced it,
            // so a superseded call's cleanup cannot drop the current task's handle.
            // See CODE_AUDIT_17 §3.4.
            if activeStreamingTaskId == taskId {
                activeStreamingTask = nil
                activeStreamingTaskId = nil
            }
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func respond(
        to prompt: String,
        generationOptions: GenerationOptionsConfiguration?
    ) async throws -> String {
        if let respond = hooks.respond {
            return try await respond(prompt)
        }
        if let generationOptions {
            return try await session.respond(
                to: Prompt(prompt),
                options: generationOptions.foundationModelsValue
            ).content
        }

        return try await session.respond(to: Prompt(prompt)).content
    }

    func recoverFromContextOverflow(
        userMessage: String,
        generationOptions: GenerationOptionsConfiguration?,
        responseMode: ResponseMode,
        onPartialResponse: (@MainActor @Sendable (String) -> Void)?
    ) async throws -> String {
        isSummarizing = true
        defer { isSummarizing = false }

        let promptWithContext: String
        do {
            let summary = try await generateConversationSummary()
            promptWithContext = createNewSession(with: summary, userMessage: userMessage)
        } catch {
            // A cancelled caller must not reset the shared session another call may be using.
            // See CODE_AUDIT_26 §3.13.
            if error is CancellationError || Task.isCancelled {
                throw error
            }
            createFreshSessionAfterOverflow()

            if let overflowResetMessage = trimmedOverflowResetMessage() {
                onPartialResponse?(overflowResetMessage)
                return overflowResetMessage
            }

            throw error
        }

        switch responseMode {
        case .streaming:
            return try await streamResponse(
                to: promptWithContext,
                generationOptions: generationOptions,
                onPartialResponse: onPartialResponse
            )
        case .oneShot:
            return try await respond(to: promptWithContext, generationOptions: generationOptions)
        }
    }

    /// How much of the conversation is summarised after an overflow: what fits beside the instructions and the summary,
    /// about half of a 4,096-token window.
    static var maximumSummaryInputCharacters: Int {
        FoundationModelInputLimiter.characterBudget(responseTokens: 1_000, overheadTokens: 1_000, maximum: 6_000)
    }

    func generateConversationSummary() async throws -> ConversationSummary {
        if let summarize = hooks.summarize {
            return try await summarize()
        }
        return try await summary(of: session.transcript)
    }

    /// Recreates the session with only the static, developer-authored base instructions —
    /// never the model-generated `summary` (see `ConversationContextBuilder.contextPrompt`'s
    /// doc comment) — and returns the continuation prompt to send as this session's first
    /// `prompt:`, carrying `summary` and `userMessage` instead.
    func createNewSession(with summary: ConversationSummary, userMessage: String) -> String {
        session = Self.makeSession(
            model: model,
            tools: configuration.tools,
            instructions: configuration.baseInstructions
        )
        sessionCount += 1

        return ConversationContextBuilder.contextPrompt(
            summary: summary,
            continuationNote: configuration.continuationNote,
            userMessage: userMessage
        )
    }

    func createFreshSessionAfterOverflow() {
        session = Self.makeSession(
            model: model,
            tools: configuration.tools,
            instructions: configuration.baseInstructions
        )
        sessionCount += 1
    }

    func trimmedOverflowResetMessage() -> String? {
        guard let message = configuration.overflowResetMessage?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !message.isEmpty else {
            return nil
        }

        return message
    }

    func latestResponseText() -> String {
        for entry in session.transcript.reversed() {
            switch entry {
            case .response:
                return entry.textContent() ?? ""
            case .prompt:
                return ""
            default:
                continue
            }
        }
        return ""
    }

    static func makeSession(
        model: SystemLanguageModel,
        tools: [any Tool],
        instructions: String
    ) -> LanguageModelSession {
        let trimmedInstructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tools.isEmpty {
            if trimmedInstructions.isEmpty {
                return LanguageModelSession(model: model, tools: tools)
            }
            return LanguageModelSession(
                model: model,
                tools: tools,
                instructions: Instructions(trimmedInstructions)
            )
        }

        if trimmedInstructions.isEmpty {
            return LanguageModelSession(model: model)
        }

        return LanguageModelSession(
            model: model,
            instructions: Instructions(trimmedInstructions)
        )
    }
}
