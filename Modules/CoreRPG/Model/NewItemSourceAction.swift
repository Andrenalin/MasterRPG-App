// @copyright André Trettin

import Foundation
import SwiftUI

/// Extra ways to make a new item that a module adds to the "+" button of its list, for example
/// "New Character from PDF". The module's own view provides it (see
/// `CharacterFromPdfPresentationModifier`) and hosts what it presents, so this module needs to
/// know neither the choices nor the views behind them. With no choices the list's "+" stays a
/// plain button.
public struct NewItemSourceAction: Sendable, Equatable {
    public struct Choice: Sendable, Equatable, Identifiable {
        public init(id: String, title: LocalizedStringResource, systemImage: String) {
            self.id = id
            self.title = title
            self.systemImage = systemImage
        }

        public let id: String
        public let title: LocalizedStringResource
        public let systemImage: String

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.id == rhs.id
        }
    }

    /// `id` should be stable across the writer's re-renders, so SwiftUI's environment diffing can
    /// skip invalidating readers when the same writer re-supplies the same closure.
    public init(
        id: EnvironmentActionIdentity = .fresh(),
        choices: [Choice],
        start: @MainActor @escaping @Sendable (String) -> Void
    ) {
        self.id = id
        self.choices = choices
        self.start = start
    }

    let id: EnvironmentActionIdentity
    public let choices: [Choice]
    private let start: @MainActor @Sendable (String) -> Void

    public var isEnabled: Bool { !choices.isEmpty }

    /// Starts the choice with this id; an unknown id does nothing.
    @MainActor
    public func callAsFunction(_ choiceId: String) {
        guard choices.contains(where: { $0.id == choiceId }) else { return }
        start(choiceId)
    }

    public static let disabled = NewItemSourceAction(id: .unconfigured, choices: []) { _ in }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.choices == rhs.choices
    }
}

public extension EnvironmentValues {
    @Entry var newItemSourceAction: NewItemSourceAction = .disabled
}

public extension FocusedValues {
    /// The focused list's extra ways to make an item, for the File menu on macOS.
    @Entry var newItemSourceAction: NewItemSourceAction?
}
