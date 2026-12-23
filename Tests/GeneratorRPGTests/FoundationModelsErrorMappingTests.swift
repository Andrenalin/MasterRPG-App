// @copyright André Trettin

#if !os(tvOS)

import Foundation
import FoundationModels
import Testing

@testable import GeneratorRPG

/// The errors of iOS 27 that are not a `LanguageModelError` map to the same messages as the others.
@Suite("Foundation Models error mapping")
struct FoundationModelsErrorMappingTests {
    private typealias Kind = FoundationModelsErrorHandler.Kind

    @Test("Session errors")
    func sessionErrors() {
        #expect(Kind(LanguageModelSession.Error.concurrentRequests) == .concurrentRequests)
        #expect(Kind(LanguageModelSession.Error.transcriptMutationWhileResponding) == .concurrentRequests)
    }

    @Test("Missing model assets")
    func assetErrors() {
        #expect(Kind(SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "x"))) == .assetsUnavailable)
    }

    @Test("Private Cloud Compute errors")
    func privateCloudErrors() {
        #expect(Kind(PrivateCloudComputeLanguageModel.Error.quotaLimitReached(.init(debugDescription: "x"))) == .quotaLimitReached)
        #expect(Kind(PrivateCloudComputeLanguageModel.Error.networkFailure(.init(debugDescription: "x"))) == .networkFailure)
        #expect(Kind(PrivateCloudComputeLanguageModel.Error.serviceUnavailable(.init(debugDescription: "x"))) == .serviceUnavailable)
    }

    @Test("A model error has its own sentence, another error none of them")
    func messages() {
        struct Other: Error {}
        #expect(Kind(Other()) == nil)

        let kinds: [Kind] = [
            .contextSizeExceeded, .assetsUnavailable, .guardrailViolation, .decodingFailure, .unsupportedGuide,
            .unsupportedLanguageOrLocale, .unsupportedCapability, .rateLimited, .concurrentRequests, .refusal, .timeout,
            .quotaLimitReached, .networkFailure, .serviceUnavailable,
        ]
        let messages = kinds.compactMap { FoundationModelsErrorHandler.message(for: $0, subject: .generation) }
        #expect(messages.count == kinds.count)
        #expect(Set(messages).count == kinds.count)
        #expect(FoundationModelsErrorHandler.message(for: .unknown, subject: .generation) == nil)
    }

    @Test("A request too long for the window is tried once more with half the input")
    func retriesWithLessInput() async throws {
        var asked: [Int] = []
        let answer = try await AnalyzerRunner.retryingWithLessInput(characters: 7_000) { characters in
            asked.append(characters)
            guard asked.count > 1 else {
                throw LanguageModelError.contextSizeExceeded(.init(contextSize: 4_096, tokenCount: 5_000, debugDescription: "x"))
            }
            return "ok"
        }
        #expect(answer == "ok")
        #expect(asked == [7_000, 3_500])
    }

    @Test("Another error is not retried")
    func otherErrorsAreNotRetried() async {
        struct Other: Error {}
        var asked = 0
        await #expect(throws: Other.self) {
            try await AnalyzerRunner.retryingWithLessInput(characters: 100) { _ -> String in
                asked += 1
                throw Other()
            }
        }
        #expect(asked == 1)
    }

    @Test("Output languages are found by the name prompts use")
    func languageByName() {
        #expect(OutputLanguage.named("German")?.id == "de")
        #expect(OutputLanguage.named("German")?.locale.identifier == "de")
        #expect(OutputLanguage.named("Klingon") == nil)
    }
}

#endif
