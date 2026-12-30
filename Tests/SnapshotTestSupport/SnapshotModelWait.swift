// @copyright André Trettin

#if !os(visionOS)

import Testing

/// Lets the tasks of a model run until `condition` holds. The snapshot targets do not compile `TestSupport`.
@MainActor
func letModelRun(until condition: () -> Bool) async throws {
    for _ in 0..<3000 where !condition() {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(condition())
}

#endif
