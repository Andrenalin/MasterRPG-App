// @copyright André Trettin

import Foundation

/// Holds a value that is built the first time it is read.
///
/// A view's `init` runs on every re-evaluation of its parent, and `State(initialValue:)` keeps
/// only the first value SwiftUI sees, so a heavy object passed there was built and thrown away
/// each time (one `StormDrop` per unit of rain strength while a slider was dragged). With a box,
/// the discarded copies cost one small allocation and never run `make`. See CODE_AUDIT_22 §8.1.
/// In CoreRPG since CODE_AUDIT_30 §8.3, for the link text and text editor models.
public final class LazyBox<Value> {
    private let make: () -> Value
    private var stored: Value?

    public init(_ make: @escaping () -> Value) {
        self.make = make
    }

    public var value: Value {
        if let stored { return stored }
        let created = make()
        stored = created
        return created
    }
}
