// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import SwiftUI
import Synchronization

// MARK: - Session Model

@Observable
@MainActor
final class GeneratorSessionModel: ConversationSessionModel {
    init(conversationEngine: ConversationEngine) {
        self.conversationEngine = conversationEngine
    }

    // session
    let conversationEngine: ConversationEngine

    /// The item this session's conversation currently belongs to — used by
    /// GeneratorRootModel.generatorController(for:itemId:) to clear the transcript
    /// when the target item changes within the same module.
    var lastItemId: UUID?

    var isLoading: Bool = false
    /// The overlay's Reduce Motion setting, for the preview and merge animations the controller
    /// starts. See CODE_AUDIT_31 §8.3.
    var reduceMotion = false

    var responseErrorContent: String = ""
    var showError: Bool = false

    // Task management for cancellation
    var currentTask: Task<Void, Never>?
    // Task management for cancellation extraction
    var currentExtractionTask: Task<Void, Never>?
    /// Monotonically increasing generation counter. `request(message:rootModel:)`
    /// bumps it before starting a new streamed conversation, and `extract(message:rootModel:)`
    /// inherits that same generation for its own stream. Every partial-stream write
    /// compares against this before landing, so a stale generation's late partial
    /// (racing a newer request/extraction) can't overwrite a newer one — cancellation
    /// alone isn't a guarantee the underlying `LanguageModelSession` stream observes
    /// `Task.isCancelled` before its next element. See CODE_AUDIT §3.5.
    private(set) var currentGeneration: Int = 0

    @discardableResult
    func startNewGeneration() -> Int {
        currentGeneration += 1
        return currentGeneration
    }

    // extracting
    var extractSession = LanguageModelSession()
    /// The instructions `extractSession` was last built with — kept so `extract(message:
    /// rootModel:generation:maxCharacters:)` can start each call with a *fresh* session built
    /// from the same instructions, instead of reusing one session (and its growing transcript)
    /// across every extraction. Reusing one session quickly approaches the on-device model's
    /// 4096-token-per-session context window. See CODE_AUDIT_17 §5.20.
    var extractInstructions: String?
    /// True while a stream is actively producing partial results. Callers that need to
    /// persist the final blocks (rather than every partial update) should watch for the
    /// true → false transition.
    var isExtracting: Bool = false
    func set(extractSession: LanguageModelSession, instructions: String) {
        self.extractSession = extractSession
        self.extractInstructions = instructions
    }
    
    // response
    var blockResponse: [BlockEntryGenModel.PartiallyGenerated] = []
}

// MARK: - Controller

struct GeneratorController: Sendable {
    @MainActor init() {
        let configuration = ConversationConfiguration(
            baseInstructions: Self.defaultInstructions,
            summaryInstructions: """
            You are an expert at summarizing conversations. Create comprehensive summaries that \
            preserve all important context and details.
            """,
            summaryPromptPreamble: """
            Please summarize the following entire conversation comprehensively. Include all key points, \
            topics discussed, user preferences, and important context that would help continue the \
            conversation naturally:
            """,
            conversationUserLabel: "User:",
            conversationAssistantLabel: "Assistant:",
            continuationNote: """
            Continue the conversation naturally, referencing this context when relevant. \
            The user's next message is a continuation of your previous discussion.
            """,
            modelUseCase: .general,
            guardrails: .default,
            enableSlidingWindow: true,
            windowThreshold: AppConfiguration.TokenManagement.windowThreshold,
            targetWindowSize: AppConfiguration.TokenManagement.targetWindowSize,
            defaultMaxContextSize: AppConfiguration.TokenManagement.defaultMaxTokens
        )
        let engine = ConversationEngine(configuration: configuration)

        self.model = GeneratorSessionModel(conversationEngine: engine)
        self.foundationManager = FoundationManager()
    }
    
    @MainActor func tearDown() {
        model.conversationEngine.cancelActiveResponse()
        model.currentTask?.cancel()
        // Without this, an in-flight extraction (its own separate session/task from the
        // conversational one above) keeps running and writing into `rootModel` after
        // teardown. See CODE_AUDIT §5.18.
        model.cancelExtraction()
    }

    let model: GeneratorSessionModel
    let foundationManager: FoundationManager

    /// The most an extraction's answer may use of the context window.
    static let maximumExtractionTokens = 1_200

    static let defaultInstructions = """
        You are a creative RPG content generator for a game master.
        Your sole purpose is to CREATE new fictional story elements, scenes, NPCs, items, or events — never to answer questions or summarize existing content.
        Every response must be original, generated fiction ready to use at the table.
        Add hooks to other possible outcomes or story threads.
        Keep responses concise unless the game master asks for detail.
        Preserve the language used by the game master.
        \(UntrustedPromptText.instruction)
    """

    @MainActor var availability: Bool {
        foundationManager.isModelAvailable
    }
    
    // MARK: - Conversation

    /// Resets the session when the focused sheet changes. `sheetIndex` (entry titles, which
    /// can originate from untrusted Foundry VTT import data) is deliberately NOT folded in
    /// here — `instructions:` is the elevated-trust channel. It's attached per-turn to the
    /// `prompt:` in `prompt(for:module:rootSheetModel:focusedContent:)` instead. See CODE_AUDIT §6.3.
    @MainActor func seedConversationContext(sheetModel: SheetModel) {
        let itemId = sheetModel.source.itemId
        guard model.lastItemId != itemId else { return }
        model.lastItemId = itemId
        model.conversationEngine.rebuild(baseInstructions: Self.defaultInstructions)
    }

    @MainActor func prepareEngine(module: NetworkModules) async {
        model.conversationEngine.prewarm()
        
        // One entry per thing, not per sentence: told to split every topic, the model made an entry
        // of each sentence of a description, of each property of an item and of each bare name.
        let extractInstructions = """
        Extract the response into individual sheet entries for module type \(module.title).
        Text about one thing is one entry, with all its sentences. Each numbered item, bullet or \
        heading that names another thing starts an entry of its own.
        A list of names is one entry that names what they are and lists them all.
        Each entry needs a concise title and its full content.
        Preserve the language of the source text.
        """

        let session = LanguageModelSession(instructions: extractInstructions)
        self.model.set(extractSession: session, instructions: extractInstructions)
        session.prewarm()
    }
            
    @MainActor func request(message: String, rootModel: SheetRootModel) {
        let previousTask = model.currentTask
        model.cancel()
        let generation = model.startNewGeneration()
        // The previous request's extraction is superseded: it writes nothing more, and its own
        // cleanup skips the flag. Left set, a failing request kept the controller from ever
        // being evicted. See CODE_AUDIT_31 §3.5.
        model.cancelExtraction()
        model.isExtracting = false
        model.isLoading = true

        let rootSheetModel = rootModel.sheetModel
        // The editor reuses `rootModel` for the next item; this request only writes while it
        // still shows the item it was started for (CODE_AUDIT_31 §3.3).
        let itemId = rootSheetModel.source.itemId
        let prompt = prompt(for: message, module: rootSheetModel.source.typeId, rootSheetModel: rootSheetModel, focusedContent: nil)

        PerformanceTrace.event("FoundationRequest", source: "conversation", count: message.count)

        let initialPreview = SheetModel(
            source: ItemRowModel(itemId: UUID(), typeId: rootSheetModel.source.typeId),
            name: "",
            description: "",
            entries: []
        )
        initialPreview.isGeneratedAnswer = true
        rootModel.updateAIPreview(initialPreview)

        model.currentTask = Task(name: "Foundation Conversation") {
            let trace = PerformanceTrace.begin(
                "FoundationConversation",
                source: "conversation",
                count: message.count
            )
            defer { trace?.end() }
            // Set deterministically rather than derived from the engine's session, which
            // `ConversationEngine` can reassign mid-flight (e.g. after a sliding-window
            // rebuild) — reading it here risked a spinner stuck `true` after an error, or
            // clearing prematurely while another operation on the swapped-in session was
            // still running. See CODE_AUDIT §5.16.
            // Only the newest request may clear the busy state: a superseded task finishing later
            // used to show an idle UI while the newer request was still generating.
            // See CODE_AUDIT_15 §5.10.
            defer {
                if model.currentGeneration == generation { model.isLoading = false }
            }
            // The cancelled predecessor may still be draining its stream on the shared session;
            // sending before it ended fails with "already responding". A predecessor that does not
            // end is not waited for forever. See CODE_AUDIT_22a §5.5.
            if let previousTask {
                await GeneratorTaskWait.end(of: previousTask, timeout: GeneratorTaskWait.predecessorTimeout)
            }
            guard !Task.isCancelled, owns(generation, itemId: itemId, in: rootModel) else { return }
            do {
                let typeId = rootSheetModel.source.typeId
                let response = try await model.conversationEngine.sendStreamingMessage(prompt) { @MainActor partialText in
                    guard owns(generation, itemId: itemId, in: rootModel) else { return }
                    let updated = SheetModel(
                        source: ItemRowModel(itemId: UUID(), typeId: typeId),
                        name: "",
                        description: Self.readableAnswer(partialText),
                        entries: []
                    )
                    updated.isGeneratedAnswer = true
                    rootModel.updateAIPreview(updated)
                }
                guard owns(generation, itemId: itemId, in: rootModel) else { return }
                model.responseErrorContent = ""
                // Without the line that talks to the game master ("Hier sind …:"), which the
                // extraction made a title of.
                extract(
                    message: GeneratedEntryCleaner.withoutChatOpening(Self.readableAnswer(response)),
                    rootModel: rootModel, generation: generation,
                    requestedCount: GeneratedEntryCleaner.requestedCount(in: message, materialStart: UntrustedPromptText.start)
                )
            } catch is CancellationError {
                // A superseded request must not touch the preview: it belongs to the newer
                // request by now, whose placeholder this used to remove until its first
                // partial arrived. See CODE_AUDIT_21 §3.10.
                guard owns(generation, itemId: itemId, in: rootModel) else { return }
                withAnimation(Animation.smooth.reduced(if: model.reduceMotion)) { rootModel.updateAIPreview(nil) }
                return
            } catch {
                guard reportsFailure(of: generation), owns(generation, itemId: itemId, in: rootModel) else { return }
                withAnimation(Animation.smooth.reduced(if: model.reduceMotion)) { rootModel.updateAIPreview(nil) }
                // Both model error types (`LanguageModelError` on iOS 27). See CODE_AUDIT_29 §4.1.
                model.responseErrorContent = FoundationModelsErrorHandler.handleError(error)
                model.showError = true
            }
        }
    }

    /// Whether a failed generation or extraction task may still write its failure into the UI:
    /// only the newest one, and never a cancelled one. A cancelled stream can end in an error
    /// other than `CancellationError`, which used to raise the error alert on a session model
    /// that is reused after the assistant was closed. See CODE_AUDIT_21 §3.10.
    @MainActor private func reportsFailure(of generation: Int) -> Bool {
        !Task.isCancelled && model.currentGeneration == generation
    }

    /// Whether a task of `generation` may still write into `rootModel`: it is the newest one, and
    /// the reused sheet root still shows the item the task was started for (CODE_AUDIT_31 §3.3).
    @MainActor private func owns(_ generation: Int, itemId: UUID, in rootModel: SheetRootModel) -> Bool {
        model.currentGeneration == generation && rootModel.sheetModel.source.itemId == itemId
    }
        
    // MARK: - Extraction

    /// `requestedCount` is the number of entries the game master asked for, if the request names one;
    /// it raises the limit `GeneratedEntryCleaner` puts on the list.
    @MainActor func extract(
        message: String, rootModel: SheetRootModel, generation: Int? = nil, requestedCount: Int? = nil, maxCharacters: Int = 6_000
    ) {
        model.cancelExtraction()
        // Start this extraction on a fresh session built from the same instructions,
        // rather than continuing to append to `extractSession`'s existing transcript —
        // otherwise every extraction call's prompt/response stayed in the transcript and
        // the on-device model's per-session context window filled after a few calls.
        // See CODE_AUDIT_17 §5.20.
        if let extractInstructions = model.extractInstructions {
            let session = LanguageModelSession(instructions: extractInstructions)
            model.set(extractSession: session, instructions: extractInstructions)
        }
        // Inherit the caller's generation (from `request(message:rootModel:)`) when
        // given, so a newer request supersedes any in-flight extraction from an
        // older one too; a standalone call starts its own generation. See CODE_AUDIT §3.5.
        let generation = generation ?? model.startNewGeneration()
        model.isExtracting = true
        let typeId = rootModel.sheetModel.source.typeId
        let itemId = rootModel.sheetModel.source.itemId
        // The titles the sheet has: a generated entry that repeats one is not new content.
        let existingTitles = rootModel.sheetModel.entries.filter { !$0.isGeneratedAnswer }.map(\.name)
        rootModel.beginAIDrafts()
        // Bounds the text fed into the extraction prompt. Unlike `prompt(for:...)`'s
        // `maxCharacters` cap on the GM's free-text request, the upstream conversational
        // generation itself has no `maximumResponseTokens` limit — an unusually long reply,
        // once wrapped in the extraction instructions and schema, could otherwise exceed the
        // extraction session's own context window on the very next call. See CODE_AUDIT §5.17.
        // Fewer characters of a dense script, and never more than fits beside the answer and the schema.
        let message = FoundationModelInputLimiter.adjustedPrefix(
            message,
            maxCharacters: FoundationModelInputLimiter.characterBudget(
                responseTokens: Self.maximumExtractionTokens, overheadTokens: 800, maximum: maxCharacters
            )
        )
        PerformanceTrace.event("FoundationRequest", source: "extraction", count: message.count)

        model.currentExtractionTask = Task(name: "Foundation Extraction") {
            let trace = PerformanceTrace.begin(
                "FoundationExtraction",
                source: "extraction",
                count: message.count
            )
            defer { trace?.end() }
            defer {
                if model.currentGeneration == generation { model.isExtracting = model.extractSession.isResponding }
            }
            var isFirstPartial = true
            var completedCount = 0
            do {
                let prompt = Prompt {
                    "\(message)"
                }
                let stream = model.extractSession.streamResponse(
                    to: prompt,
                    generating: [BlockEntryGenModel].self,
                    includeSchemaInPrompt: true,
                    options: GenerationOptions(maximumResponseTokens: Self.maximumExtractionTokens)
                )

                for try await partialResponse in stream {
                    guard owns(generation, itemId: itemId, in: rootModel) else { return }
                    let snapshot = partialResponse.content
                    self.model.blockResponse = snapshot
                    guard !snapshot.isEmpty else { continue }

                    if isFirstPartial {
                        isFirstPartial = false
                        withAnimation(Animation.smooth.reduced(if: model.reduceMotion)) { rootModel.updateAIPreview(nil) }
                    }

                    let completedSnapshot = snapshot.dropLast()
                    if completedSnapshot.count > completedCount {
                        completedCount = completedSnapshot.count
                        // Cleaned as a whole: titles and order of the cleaned beginning never change
                        // when the list grows, so the merge by position keeps what is shown.
                        let completedEntries = makeSheetEntries(
                            from: completedSnapshot, existingTitles: existingTitles, requestedCount: requestedCount, typeId: typeId
                        )
                        if !completedEntries.isEmpty {
                            // Merged by position: drafts taken over meanwhile stay out. See CODE_AUDIT_31 §5.29.
                            withAnimation(Animation.smooth.reduced(if: model.reduceMotion)) { rootModel.mergeAIGenerated(completedEntries) }
                        }
                    }

                    if let last = snapshot.last {
                        let preview = SheetModel(
                            source: ItemRowModel(itemId: UUID(), typeId: typeId),
                            name: last.title ?? "",
                            description: last.content ?? "",
                            entries: []
                        )
                        preview.isGeneratedAnswer = true
                        rootModel.updateAIPreview(preview)
                    }
                }

                guard owns(generation, itemId: itemId, in: rootModel) else { return }
                var finalEntries = makeSheetEntries(
                    from: self.model.blockResponse, existingTitles: existingTitles, requestedCount: requestedCount, typeId: typeId
                )
                // The extraction at times stops after a few words or gives nothing usable. While no
                // draft is shown yet, the answer the game master has seen becomes the entry instead.
                let extracted = self.model.blockResponse.reduce(0) { $0 + ($1.title?.count ?? 0) + ($1.content?.count ?? 0) }
                if completedCount == 0, finalEntries.isEmpty || Self.isFragment(length: extracted, of: message) {
                    let read = makeSheetEntries(
                        entries: Self.answerEntries(message), existingTitles: existingTitles, requestedCount: requestedCount, typeId: typeId
                    )
                    if !read.isEmpty { finalEntries = read }
                }
                withAnimation(Animation.smooth.reduced(if: model.reduceMotion)) { rootModel.mergeAIGenerated(finalEntries) }
                withAnimation(Animation.smooth.reduced(if: model.reduceMotion)) { rootModel.updateAIPreview(nil) }

            } catch is CancellationError {
                // Torn down or superseded, not a failure. The preview is only this task's to
                // clear while no newer request owns it. See CODE_AUDIT_21 §3.10.
                guard owns(generation, itemId: itemId, in: rootModel) else { return }
                withAnimation(Animation.smooth.reduced(if: model.reduceMotion)) { rootModel.updateAIPreview(nil) }
            } catch {
                guard reportsFailure(of: generation), owns(generation, itemId: itemId, in: rootModel) else { return }
                withAnimation(Animation.smooth.reduced(if: model.reduceMotion)) { rootModel.updateAIPreview(nil) }
                // The guardrails refuse to extract an answer they let the model write now and then.
                // The game master has seen that answer: it is read in code instead of being lost.
                if completedCount == 0 {
                    let drafts = makeSheetEntries(
                        entries: Self.answerEntries(message), existingTitles: existingTitles, requestedCount: requestedCount, typeId: typeId
                    )
                    if !drafts.isEmpty {
                        rootModel.mergeAIGenerated(drafts)
                        return
                    }
                }
                // The shared handler `request()`'s catch block uses, for both model error types
                // (`LanguageModelError` on iOS 27). See CODE_AUDIT §5.15, CODE_AUDIT_29 §4.1.
                model.responseErrorContent = FoundationModelsErrorHandler.handleError(error)
                model.showError = true
            }
        }
    }
}

extension GeneratorController {
    /// The prompt part for the sheet index: empty without an index, otherwise a heading and the
    /// index as fenced material.
    static func sheetIndexSection(_ sheetIndex: String) -> String {
        guard !sheetIndex.isEmpty else { return "" }
        return "\n\nThe setting, as the existing sheet entries describe it. The new content takes place there; do NOT summarize or answer from these entries:\n\(UntrustedPromptText.fenced(sheetIndex))"
    }
}

private extension GeneratorController {
    // MARK: Prompt & Sheet Building

    @MainActor func compactSheetIndex(from sheetModel: SheetModel, maxCharacters: Int = 900) -> String {
        var parts: [String] = []

        let name = sheetModel.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            parts.append("Sheet: \"\(name)\"")
        }

        let entryLines = sheetModel.entries
            .filter { !$0.isGeneratedAnswer }
            .compactMap { entry in
                SheetIndexLine.line(name: entry.name, content: UntrustedPromptText.withoutOrders(entry.description))
            }

        if !entryLines.isEmpty {
            parts.append("Entries:\n" + entryLines.joined(separator: "\n"))
        }

        let text = parts.joined(separator: "\n")
        return FoundationModelInputLimiter.adjustedPrefix(text, maxCharacters: maxCharacters)
    }
    
    /// The draft entries for what the extraction has written so far: cleaned by
    /// `GeneratedEntryCleaner`, which keeps the cleaned beginning of a list the same when the list grows.
    @MainActor func makeSheetEntries(
        from partials: some Sequence<BlockEntryGenModel.PartiallyGenerated>,
        existingTitles: [String],
        requestedCount: Int?,
        typeId: NetworkModules
    ) -> [SheetModel] {
        let raw = partials.map { GeneratedEntryCleaner.Entry(title: $0.title ?? "", content: $0.content ?? "") }
        return makeSheetEntries(entries: raw, existingTitles: existingTitles, requestedCount: requestedCount, typeId: typeId)
    }

    @MainActor func makeSheetEntries(
        entries raw: [GeneratedEntryCleaner.Entry],
        existingTitles: [String],
        requestedCount: Int?,
        typeId: NetworkModules
    ) -> [SheetModel] {
        GeneratedEntryCleaner().cleaned(raw, existingTitles: existingTitles, requestedCount: requestedCount).map { entry in
            let sheetEntry = SheetModel(
                source: ItemRowModel(itemId: UUID(), typeId: typeId),
                name: entry.title,
                description: entry.content,
                entries: []
            )
            sheetEntry.isGeneratedAnswer = true
            return sheetEntry
        }
    }
    
    // focusedContent is reserved for the focused-entry feature (not yet wired).
    @MainActor func prompt(for message: String, module: NetworkModules, rootSheetModel: SheetModel, focusedContent: SheetModel?, maxCharacters: Int = 2_800) -> String {
        // Bound the GM's free-text request itself, not just the sheetIndex
        // context below — `maxCharacters` previously went unused here. See
        // CODE_AUDIT §5.3.
        let trimmed = FoundationModelInputLimiter.adjustedPrefix(
            message.trimmingCharacters(in: .whitespacesAndNewlines), maxCharacters: maxCharacters
        )
        let userRequest = trimmed.isEmpty ? "Generate useful new content for this sheet." : trimmed
        var result = "Generate new fictional RPG content for the \(module.title) sheet.\nGame master's request: \(userRequest)"

        // Sheet entry names can originate from untrusted Foundry VTT import data, so this
        // stays in the prompt: rather than being folded into instructions:. See CODE_AUDIT §6.3.
        // The index goes in the fenced material block with the block markers removed, so an
        // imported entry name cannot close it or pose as an instruction. See CODE_AUDIT_26 §6.15.
        result += Self.sheetIndexSection(compactSheetIndex(from: rootSheetModel))
        // Last, so it is the closest to the answer: the sheet index is often in another language
        // than the request, and the model answered in the index's. Empty when the language is unclear.
        let language = GeneratorRequestLanguage.answerLine(forRequest: trimmed)
        if !language.isEmpty {
            result += "\n\n" + language
        }
        return result
    }
}

extension GeneratorController {
    static let refineRequest = "Refine and expand the story around the entry in the material block."

    /// The answer without the markup tags the model wraps it in: the markers of the material
    /// block, copied from the prompt, and ones it makes up after them ("<names>", "<item …>").
    nonisolated static func readableAnswer(_ answer: String) -> String {
        UntrustedPromptText.withoutMarkers(answer)
            .replacing(#/</?(?:names?|item|scene|entry|npc|location|rumou?r|answer|response)\b[^<>\n]{0,60}>/#.ignoresCase(), with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether an extraction of `length` characters keeps less than a third of an answer that is
    /// long enough to judge: the extraction copies the answer, so that much is no summary of it.
    nonisolated static func isFragment(length: Int, of answer: String) -> Bool {
        answer.count > 200 && length < answer.count / 3
    }

    /// The answer's entries, read in code for when the extraction fails: one for each numbered
    /// item, heading or bold-led paragraph when there are at least two, else the whole answer.
    /// Empty for an empty answer. `GeneratedEntryCleaner` merges hooks into the entry before them
    /// and cuts the list to length.
    nonisolated static func answerEntries(_ answer: String) -> [GeneratedEntryCleaner.Entry] {
        var blocks: [[Substring]] = [[]]
        var startCount = 0
        for line in answer.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", omittingEmptySubsequences: false) {
            if line.prefixMatch(of: #/\s*(\d+[.)]\s|#{1,6}\s|\*\*[^*]+\*\*)/#) != nil {
                // Text before the first item stays with it.
                if startCount > 0 { blocks.append([]) }
                startCount += 1
            }
            blocks[blocks.count - 1].append(line)
        }
        if startCount < 2 { blocks = [blocks.flatMap { $0 }] }
        return blocks.compactMap { lines in
            let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let titleLine = lines.first { $0.prefixMatch(of: #/\s*(\d+[.)]\s|#{1,6}\s|\*\*[^*]+\*\*)/#) != nil }
                ?? lines.first { !$0.allSatisfy(\.isWhitespace) }
            guard !text.isEmpty, let titleLine else { return nil }
            var title = GeneratedEntryCleaner.plainTitle(String(titleLine))
            for separator in [" – ", " — ", " - ", ": "] {
                if let range = title.range(of: separator) { title = String(title[..<range.lowerBound]) }
            }
            let words = title.split(whereSeparator: \.isWhitespace)
            title = GeneratedEntryCleaner.plainTitle(words.prefix(GeneratedEntryCleaner().fallbackTitleWords).joined(separator: " "))
            return GeneratedEntryCleaner.Entry(title: title, content: text)
        }
    }

    /// The "Refine and expand" request for a focused entry: a fixed sentence, then the entry's
    /// name and text in the fenced material block, bounded so the block's end marker survives
    /// the request limit of `prompt(for:)`. The imported text went into the request as plain
    /// text, where it could pose as instructions. See CODE_AUDIT_31 §6.3.
    /// Sentences of the entry that give the model orders are left out: the small on-device model
    /// follows them whatever its instructions say (`UntrustedPromptText.withoutOrders`).
    nonisolated static func refineMessage(name: String, content: String, maxCharacters: Int = 2_800) -> String {
        let overhead = refineRequest.count + UntrustedPromptText.start.count + UntrustedPromptText.end.count + 3
        let material = content.isEmpty ? name : "\(name): \(content)"
        let bounded = FoundationModelInputLimiter.adjustedPrefix(
            UntrustedPromptText.withoutMarkers(UntrustedPromptText.withoutOrders(material)), maxCharacters: max(0, maxCharacters - overhead)
        )
        return refineRequest + "\n" + UntrustedPromptText.fenced(bounded)
    }
}

#endif

