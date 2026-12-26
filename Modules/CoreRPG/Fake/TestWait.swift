// @copyright André Trettin

import Foundation

#if DEBUG
/// Waits until `condition` holds, polling briefly, and gives up after `timeout`. For tests that
/// await an observation-driven or asynchronous update: a fixed sleep is flaky under load (TSan
/// batches) and needlessly slow otherwise. Returns whether the condition held, so state it in an
/// expectation. The default is as long as `awaitCondition`'s: a wait that succeeds returns at once,
/// and a short one flakes when a full parallel run starves the main actor.
/// See CODE_AUDIT_19 §9.26, CODE_AUDIT_Test_2 §3.1.
@MainActor
public func waitUntil(
    timeout: Duration = .seconds(120),
    _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}
#endif
