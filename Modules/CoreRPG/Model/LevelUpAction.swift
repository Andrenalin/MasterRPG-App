// @copyright André Trettin

import Foundation
import SwiftUI

/// "Level Up…" of a Character's context menu. The Character list provides it when a level-up Rule can be followed;
/// everywhere else it stays disabled and the menu offers no such action.
public struct LevelUpAction: Sendable, Equatable {
    public init(id: EnvironmentActionIdentity = .fresh(), levelUp: @MainActor @escaping @Sendable (UUID) -> Void) {
        self.id = id
        self.levelUp = levelUp
        self.isEnabled = true
    }

    private init() {
        id = .unconfigured
        levelUp = { _ in }
        isEnabled = false
    }

    let id: EnvironmentActionIdentity
    private let levelUp: @MainActor @Sendable (UUID) -> Void
    public let isEnabled: Bool

    @MainActor
    public func callAsFunction(_ itemId: UUID) {
        levelUp(itemId)
    }

    public static let disabled = LevelUpAction()

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.isEnabled == rhs.isEnabled
    }
}

public extension EnvironmentValues {
    @Entry var levelUpAction: LevelUpAction = .disabled
}
