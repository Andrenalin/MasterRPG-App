// @copyright André Trettin

import Foundation

public final class Resources {
    private init() {}

    public static let bundle = Bundle.ruleModule
}

public extension Bundle {
    static let ruleModule = Bundle(for: Resources.self)
}

extension Bundle {
    /// The name the other modules use for their own bundle.
    static var module: Bundle { ruleModule }
}
