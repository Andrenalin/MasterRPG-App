// @copyright André Trettin

import SwiftUI

public enum ValidatePhase: String, Sendable {
    case repairFolders
    case validateLinks
    case saveChanges

    /// Localized: shown as plain text, these were English in every language.
    /// See CODE_AUDIT_30 §8.4.
    public var title: String {
        switch self {
        case .repairFolders: String(localized: "Repair Folders", bundle: .module, comment: "Phase of Validate & Repair.")
        case .validateLinks: String(localized: "Validate Links", bundle: .module, comment: "Phase of Validate & Repair.")
        case .saveChanges: String(localized: "Saving Changes", bundle: .module, comment: "Phase of Validate & Repair.")
        }
    }
}

@MainActor @Observable public final class ValidateRepairModel {
    public init(total: Int = 0, current: Int = 0, currentModule: NetworkModules = .none, currentSection: String = "", currentPhase: ValidatePhase = .repairFolders) {
        self.total = total
        self.current = current
        self.currentModule = currentModule
        self.currentSection = currentSection
        self.currentPhase = currentPhase
    }

    public var total: Int = 0
    public var current: Int = 0

    public var currentModule: NetworkModules = .none
    public var currentSection: String = ""
    public var currentPhase: ValidatePhase = .repairFolders

    public func increaseCurrent() {
        current += 1
    }

    public func update(module: NetworkModules) {
        self.currentModule = module
    }

    public func update(section: String) {
        self.currentSection = section
    }

    public func update(total: Int) {
        self.total = total
    }

    public func update(phase: ValidatePhase) {
        self.currentPhase = phase
    }
}

