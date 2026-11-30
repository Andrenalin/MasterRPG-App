// @copyright André Trettin

import Foundation
import Testing

@testable import SpaceRPG

@Suite("Code audit 31: space concurrency")
struct CodeAudit31SpaceConcurrencyTests {
    /// §3.4: poses sampled while easing into a remote transform are not local input.
    @Test("The send loop stays quiet during a remote ease and resumes after it")
    func remoteEaseSuppressesSends() {
        let start = ContinuousClock.now
        var gate = SpaceRemoteEaseGate()
        #expect(!gate.suppressesSend(at: start, isManipulating: false))

        gate.noteRemoteEase(at: start, duration: .milliseconds(100))

        #expect(gate.suppressesSend(at: start.advanced(by: .milliseconds(60)), isManipulating: false))
        // A local gesture always sends.
        #expect(!gate.suppressesSend(at: start.advanced(by: .milliseconds(60)), isManipulating: true))
        #expect(!gate.suppressesSend(at: start.advanced(by: .milliseconds(200)), isManipulating: false))
    }
}
