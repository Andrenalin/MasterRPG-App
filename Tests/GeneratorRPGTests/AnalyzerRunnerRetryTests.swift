// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Synchronization
import Testing

@testable import GeneratorRPG

/// The PDF analysis retries once when the on-device guardrail rejects a harmless document; every
/// other error and a second rejection still reach the person.
@Suite("Analyzer runner retry")
struct AnalyzerRunnerRetryTests {
    struct RetryableError: Error {}
    struct OtherError: Error {}

    /// Counts how often a body ran.
    final class Attempts: Sendable {
        private let count = Mutex(0)

        var value: Int { count.withLock { $0 } }

        /// Counts one run and returns its number, starting at 1.
        @discardableResult
        func next() -> Int {
            count.withLock { count in
                count += 1
                return count
            }
        }
    }

    @Test("A retryable error runs the body once more and returns its result")
    func retriesOnce() async throws {
        let attempts = Attempts()

        let result = try await AnalyzerRunner.retryingOnce(when: { $0 is RetryableError }) {
            if attempts.next() == 1 { throw RetryableError() }
            return "result"
        }

        #expect(result == "result")
        #expect(attempts.value == 2)
    }

    @Test("A second retryable error is thrown, no third run")
    func retriesOnlyOnce() async {
        let attempts = Attempts()

        await #expect(throws: RetryableError.self) {
            try await AnalyzerRunner.retryingOnce(when: { $0 is RetryableError }) { () async throws -> String in
                attempts.next()
                throw RetryableError()
            }
        }
        #expect(attempts.value == 2)
    }

    @Test("Other errors and cancellation are not retried")
    func otherErrorsAreNotRetried() async {
        let attempts = Attempts()

        await #expect(throws: OtherError.self) {
            try await AnalyzerRunner.retryingOnce(when: { $0 is RetryableError }) { () async throws -> String in
                attempts.next()
                throw OtherError()
            }
        }
        await #expect(throws: CancellationError.self) {
            try await AnalyzerRunner.retryingOnce(when: { _ in true }) { () async throws -> String in
                attempts.next()
                throw CancellationError()
            }
        }
        #expect(attempts.value == 2)
    }

    @Test("Without retriesGuardrailOnce a model error is mapped after one run")
    func runWithoutRetryRunsOnce() async {
        let attempts = Attempts()

        await #expect(throws: PdfSummaryAnalysisError.self) {
            try await AnalyzerRunner.run(subject: .pdfAnalysis) { () async throws -> String in
                attempts.next()
                throw OtherError()
            }
        }
        #expect(attempts.value == 1)
    }
}

#endif
