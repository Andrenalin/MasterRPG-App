// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

@MainActor
@Suite("A run of a PDF import")
struct PdfImportRunnerTests {
    /// Holds a step until the test lets it go on.
    @MainActor
    private final class Gate {
        private var continuation: CheckedContinuation<Void, Never>?
        var isWaiting: Bool { continuation != nil }

        func wait() async {
            await withCheckedContinuation { continuation = $0 }
        }

        func open() {
            continuation?.resume()
            continuation = nil
        }
    }

    @MainActor
    private final class Log {
        var ends: [String] = []
        var steps: [String] = []
        /// Operations that are over, so a check that nothing more happened runs after them.
        var returned = 0

        func end(_ result: PdfImportRun<Int>.Result) {
            switch result {
            case .finished(let value): ends.append("finished \(value)")
            case .failed: ends.append("failed")
            case .cancelled: ends.append("cancelled")
            }
        }
    }

    private struct Failure: Error {}

    @Test("A Cancel before the save abandons the run at once, and nothing is saved")
    func cancelBeforeSave() async throws {
        let run = PdfImportRun<Int>()
        let log = Log()
        let gate = Gate()
        run.start { id in
            defer { log.returned += 1 }
            await gate.wait()
            _ = try await run.save(id) { log.steps.append("save"); return 1 }
        } onEnd: { log.end($0) }
        try #require(await awaitCondition { gate.isWaiting })

        run.cancel()

        #expect(log.ends == ["cancelled"])
        gate.open()
        try #require(await awaitCondition { log.returned == 1 })
        #expect(log.ends == ["cancelled"])
        #expect(log.steps.isEmpty)
    }

    @Test("A Cancel during the save lets it finish, skips what follows and ends with what was saved")
    func cancelDuringSave() async throws {
        let run = PdfImportRun<Int>()
        let log = Log()
        let gate = Gate()
        run.start { id in
            _ = try await run.save(id) {
                await gate.wait()
                log.steps.append("saved, cancelled: \(Task.isCancelled)")
                return 7
            }
            await run.afterSave(id) { log.steps.append("describe") }
        } onEnd: { log.end($0) }
        try #require(await awaitCondition { gate.isWaiting })

        run.cancel()

        #expect(run.isStopping)
        #expect(log.ends.isEmpty)
        gate.open()
        try #require(await awaitCondition { !log.ends.isEmpty })
        #expect(log.ends == ["finished 7"])
        #expect(log.steps == ["saved, cancelled: false"])
        #expect(!run.isStopping)
    }

    @Test("A Cancel after the save ends the run at once with what was saved")
    func cancelAfterSave() async throws {
        let run = PdfImportRun<Int>()
        let log = Log()
        let gate = Gate()
        run.start { id in
            defer { log.returned += 1 }
            _ = try await run.save(id) { 3 }
            await run.afterSave(id) { await gate.wait() }
        } onEnd: { log.end($0) }
        try #require(await awaitCondition { gate.isWaiting })

        run.cancel()

        #expect(log.ends == ["finished 3"])
        gate.open()
        try #require(await awaitCondition { log.returned == 1 })
        #expect(log.ends == ["finished 3"])
    }

    @Test("A save that makes nothing and an error fail; an abandoned run reports nothing")
    func failuresAndAbandon() async throws {
        let run = PdfImportRun<Int>()
        let log = Log()
        run.start { id in
            guard try await run.save(id, { nil }) != nil else { throw Failure() }
        } onEnd: { log.end($0) }
        try #require(await awaitCondition { log.ends.count == 1 })
        #expect(log.ends == ["failed"])

        let gate = Gate()
        run.start { _ in
            defer { log.returned += 1 }
            await gate.wait()
        } onEnd: { log.end($0) }
        let oldRun = run.runId
        try #require(await awaitCondition { gate.isWaiting })
        run.abandon()
        gate.open()
        try #require(await awaitCondition { log.returned == 1 })

        #expect(!run.isCurrent(oldRun))
        #expect(log.ends == ["failed"])
    }
}
