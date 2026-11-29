// @copyright André Trettin

import Foundation
import CloudKit
import os.log
import SwiftUI

public enum CloudKitAccountStatus: Sendable {
    case notChecked
    case noAccount
    case available
    /// The device is under a restriction the user can't fix from within this app (e.g.
    /// Screen Time / MDM). Distinct from `.unavailable` so the UI doesn't imply retrying
    /// might help. See CODE_AUDIT §8.1.
    case restricted
    /// A transient, often self-resolving condition (per `CKAccountStatus.temporarilyUnavailable`,
    /// e.g. mid account-migration). Distinct from `.unavailable` so the UI can suggest
    /// retrying instead of implying a persistent problem. See CODE_AUDIT §8.1.
    case temporarilyUnavailable
    case unavailable

    /// Literal keys, so the catalog extracts and translates them; the `localizedString` lookup
    /// of a plain string was never extracted. See CODE_AUDIT_30 §8.4.
    public var title: String {
        switch self {
        case .notChecked:
            String(localized: "Not checked", bundle: .module, comment: "iCloud account status before the first check.")
        case .noAccount:
            String(localized: "No Account", bundle: .module, comment: "iCloud account status: no account is signed in.")
        case .available:
            String(localized: "Available", bundle: .module, comment: "iCloud account status: iCloud can be used.")
        case .restricted:
            String(localized: "Restricted by Device Settings", bundle: .module, comment: "iCloud account status: Screen Time or a device profile blocks iCloud.")
        case .temporarilyUnavailable:
            String(localized: "Temporarily Unavailable", bundle: .module, comment: "iCloud account status: iCloud cannot be used right now.")
        case .unavailable:
            String(localized: "Unavailable", bundle: .module, comment: "iCloud account status: iCloud cannot be used.")
        }
    }
}

public struct CloudKitAccountController {
    public static func checkAccountStatus() async -> CloudKitAccountStatus {
        let result = CKContainer.default().accountStatus
        do {
            let status = try await result()
            switch status {
            case .available:
                return .available
            case .noAccount:
                return .noAccount
            case .restricted:
                return .restricted
            case .temporarilyUnavailable:
                return .temporarilyUnavailable
            case .couldNotDetermine:
                return .unavailable
            @unknown default:
                return .unavailable
            }
        } catch {
            Logger.persistenceController.error("Cannot check iCloud account: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
        }
        return .unavailable
    }
}
