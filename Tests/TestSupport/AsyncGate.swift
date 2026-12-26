// @copyright André Trettin

/// Holds back whoever calls `wait()` until `open()`, so a test decides the order of two pieces of work instead of guessing it
/// with yields or sleeps.
actor AsyncGate {
    private var isOpen = false
    private var arrived = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    private var watchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func wait() async {
        arrived += 1
        for watcher in watchers where watcher.count <= arrived { watcher.continuation.resume() }
        watchers.removeAll { $0.count <= arrived }
        guard !isOpen else { return }
        await withCheckedContinuation { held.append($0) }
    }

    /// Lets everyone through, now and from now on.
    func open() {
        isOpen = true
        release()
    }

    /// Lets the ones held now through; a later `wait()` is held again, like the next sleep of a timer.
    func release() {
        for continuation in held { continuation.resume() }
        held = []
    }

    /// Returns once `wait()` has been called `count` times.
    func arrival(count: Int = 1) async {
        guard arrived < count else { return }
        await withCheckedContinuation { watchers.append((count, $0)) }
    }
}
