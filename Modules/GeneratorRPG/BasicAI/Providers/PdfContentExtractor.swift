// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import PDFKit
import os.log

/// What "Extract PDF Text" reads of a PDF, for the screen that shows the result.
public enum PdfContentExtractionLimits {
    /// The pages that are read, from the first one.
    public static let maximumPages = 20
}

/// Foundation Models-based PDF block extractor for table/adventure content
struct PdfContentExtractor: Sendable {

    // MARK: - Configuration

    /// Maximum number of pages to process
    private let maxPages: Int

    /// Maximum characters of one request. The model writes the text back as blocks, so it
    /// counts twice against the context window; see `defaultPageCharacters`. A longer page is
    /// read in pieces.
    private let maxCharacters: Int

    /// Tokens of the instructions, the schema and the prompt framing.
    private static let overheadTokens = 1_000

    /// The default budget of one request. The answer repeats the text and adds titles and structure, so the text
    /// gets two fifths of what the window has left and the answer the rest. See CODE_AUDIT_28 §7.13.
    static let defaultPageCharacters = (FoundationModelInputLimiter.contextWindowTokens - overheadTokens) * 2 / 5
        * FoundationModelInputLimiter.charactersPerToken

    static func responseTokenLimit(forPageText text: String) -> Int {
        FoundationModelInputLimiter.responseTokenBudget(inputCharacters: text.count, overheadTokens: overheadTokens)
    }
    
    /// Instructions for the model
    private let instructions: String
    
    // MARK: - Initialization
    
    public init(
        maxPages: Int = PdfContentExtractionLimits.maximumPages,
        maxCharacters: Int = Self.defaultPageCharacters,
        instructions: String? = nil
    ) {
        self.maxPages = maxPages
        self.maxCharacters = maxCharacters
        self.instructions = (instructions ?? Self.defaultInstructions) + "\n" + UntrustedPromptText.instruction
    }
    
    public func extractWithProgress(
        from pdfDocument: PDFDocument,
        resultModel: PdfContentExtractionResultModel
    ) async throws -> [BlockEntryGenModel] {
        // Check model availability
        guard SystemLanguageModel.default.availability == .available else {
            throw PdfSummaryAnalysisError.modelUnavailable
        }
        
        // Validate document
        guard pdfDocument.pageCount > 0 else {
            throw PdfSummaryAnalysisError.emptyDocument
        }
        
        let pageLimit = min(maxPages, pdfDocument.pageCount)
        
        // Extract text from PDF (off the main actor, see `PdfPageTextReader`)
        let extractedText = try await extractText(from: pdfDocument, pageLimit: pageLimit)
        let pageCount = pdfDocument.pageCount
        
        guard !extractedText.isEmpty else {
            throw PdfSummaryAnalysisError.textExtractionFailed
        }
        
        // Generate without streaming for array types
        // Note: Foundation Models streaming for arrays doesn't provide complete objects incrementally
        var blocks: [BlockEntryGenModel] = []
        // The pages whose generation failed, and why the last one did. They were only logged:
        // the caller got what the other pages gave, or an empty result as a success when
        // every page had failed. See CODE_AUDIT_21 §5.28.
        var failedPages: [Int] = []
        var lastFailure = ""
        
        // Each page deliberately gets its own fresh session rather than
        // reusing one across the whole PDF: Apple's on-device model has a
        // 4096-token context window *per session* (TN3193, "Managing the
        // on-device foundation model's context window"), and that
        // window is shared by every prior prompt/response in a session's
        // transcript. Reusing one session across up to `maxPages` pages
        // (each up to `maxCharacters` ≈ 1750+ tokens of input, plus the
        // generated schema/output) would very quickly exceed that
        // budget and start throwing `.exceededContextWindowSize` on
        // pages that succeed today — TN3193's own guidance for a task
        // like this is exactly the opposite: split it across multiple
        // sessions. What *was* genuinely wasteful is `prewarm()`
        // ("preload... within a few seconds" of an expected need) being
        // called immediately before the very `respond(to:)` it's meant
        // to prepare for, with nothing to overlap. Instead, the *next*
        // page's session is created and prewarmed while the *current*
        // page's response is still generating, so its warm-up is hidden
        // behind real work instead of adding pure serial latency to
        // every page. See CODE_AUDIT_10 §7.2.
        var upcomingSession = LanguageModelSession(instructions: instructions)
        upcomingSession.prewarm()

        for (index, page) in extractedText.enumerated() {
            // A cancelled extraction stops here instead of walking (and building a
            // session for) every remaining page. See CODE_AUDIT_18 §3.4.
            try Task.checkCancellation()
            // Report progress for current page. `setPageProgress` is itself `@MainActor`
            // — `await` alone hops there, no `MainActor.run` wrapper needed (a cross-actor
            // property *write*, unlike a read, can't compose as `await obj.property = value`).
            await resultModel.setPageProgress(PdfAnalysisProgress(currentPage: page.pageNumber, totalPages: pageLimit))
            
            let session = upcomingSession
            if index + 1 < extractedText.count {
                upcomingSession = LanguageModelSession(instructions: instructions)
                upcomingSession.prewarm()
            }

            // A single page's `respond` failing (guardrail trip, transient context
            // overflow, rate limit) used to rethrow out of the whole loop, discarding
            // every block already extracted from earlier pages. Catch per page instead
            // and keep going, so a long PDF still returns whatever it could extract
            // plus a diagnostic for the page(s) that failed. See CODE_AUDIT_17 §5.20.
            do {
                let response = try await session.respond(
                    to: buildPrompt(with: page.text, pageNumber: page.pageNumber, pageCount: pageCount),
                    generating: [BlockEntryGenModel].self,
                    options: GenerationOptions(maximumResponseTokens: Self.responseTokenLimit(forPageText: page.text))
                )
                blocks.append(contentsOf: response.content)
            } catch is CancellationError {
                // Cancellation ends the whole extraction; only real per-page failures
                // are skipped (CODE_AUDIT_17 §5.20). See CODE_AUDIT_18 §3.4.
                throw CancellationError()
            } catch {
                lastFailure = FoundationModelsErrorHandler.message(for: error, subject: .pdfExtraction)
                if failedPages.last != page.pageNumber { failedPages.append(page.pageNumber) }
                Logger.generatorRPG.error("PdfContentExtractor: page \(page.pageNumber, privacy: .public) failed: \(lastFailure, privacy: .private)")
            }
            
            // Update extraction progress with accumulated blocks
            await resultModel.setExtractionProgress(blocks)
        }
        await resultModel.setFailedPages(failedPages)
        // No page gave anything: that is a failure, not an empty document.
        if blocks.isEmpty, failedPages.count == Set(extractedText.map(\.pageNumber)).count {
            throw PdfSummaryAnalysisError.generationFailed(lastFailure)
        }
        return blocks
    }
    
    // MARK: - Private Methods
    
    /// One request's text and the page it comes from.
    struct Piece: Equatable, Sendable {
        var pageNumber: Int
        var text: String
    }

    private func extractText(from pdfDocument: PDFDocument, pageLimit: Int) async throws -> [Piece] {
        let pages = try await PdfPageTextReader.pages(of: .init(document: pdfDocument), pageLimit: pageLimit)
        return pages.flatMap { page in
            Self.pieces(of: page.text, maxCharacters: maxCharacters).map { Piece(pageNumber: page.pageNumber, text: $0) }
        }
    }

    /// `text` in pieces that each fit one request, nothing left out. A piece ends at a paragraph, a line or a sentence
    /// where one is in its second half, else at a word.
    static func pieces(of text: String, maxCharacters: Int) -> [String] {
        var rest = Substring(text)
        var pieces: [String] = []
        while !rest.isEmpty {
            let limit = FoundationModelInputLimiter.scriptAdjustedLimit(for: rest, maxCharacters: maxCharacters)
            guard rest.count > limit else {
                pieces.append(String(rest))
                break
            }
            let head = rest.prefix(limit)
            let half = head.index(head.startIndex, offsetBy: head.count / 2)
            let second = head[half...]
            var end = head.endIndex
            for separator in ["\n\n", "\n", ". ", "。", " "] {
                if let found = second.range(of: separator, options: .backwards) {
                    end = found.upperBound
                    break
                }
            }
            pieces.append(String(rest[rest.startIndex..<end]))
            rest = rest[end...]
        }
        return pieces.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    
    /// The page text is fenced as untrusted material, like on every other path that sends imported
    /// text to the model. See CODE_AUDIT_28 §6.6.
    func buildPrompt(with text: String, pageNumber: Int, pageCount: Int) -> String {
        """
        Extract structured content blocks from this PDF document.
        This is page \(pageNumber) from \(pageCount)

        \(UntrustedPromptText.fenced(text))
        """
    }
    
    
    // MARK: - Constants
    
    private static let defaultInstructions = """
    Your task is to extract the content. Do not summarize or change the text, except spelling, or if the text is misplaced. Don't change the content language!
    """
}

#endif
