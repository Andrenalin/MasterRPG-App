// @copyright André Trettin

#if !os(tvOS)

import Foundation
import FoundationModels

/// Why a request of one of the writers failed. A writer used to skip the part it could not write and say nothing, so an
/// Adventure without creatures or loot looked finished.
public enum AdventureWriterFailure: Error, Equatable, Sendable, LocalizedError {
    /// Too many requests in a short time.
    case rateLimited
    /// Private Cloud Compute cannot be used now: the usage limit, the network or the service.
    case privateCloud
    /// The model does not write the chosen language.
    case unsupportedLanguage
    /// The model or its assets are not there.
    case unavailable
    /// This request failed (a guardrail, too much text, an answer that could not be read); the next one may work.
    case other

    public init(_ error: any Error) {
        self = Self.kind(of: error)
    }

    private static func kind(of error: any Error) -> AdventureWriterFailure {
        if let failure = error as? AdventureWriterFailure { return failure }
        if error as? AdventureWriterError == .unavailable { return .unavailable }
        if #available(anyAppleOS 27.0, *) {
            if error is PrivateCloudComputeLanguageModel.Error { return .privateCloud }
            if error is SystemLanguageModel.Error { return .unavailable }
            if let error = error as? LanguageModelError {
                switch error {
                case .rateLimited: return .rateLimited
                case .unsupportedLanguageOrLocale: return .unsupportedLanguage
                default: return .other
                }
            }
        }
        switch error as? LanguageModelSession.GenerationError {
        case .rateLimited: return .rateLimited
        case .assetsUnavailable: return .unavailable
        case .unsupportedLanguageOrLocale: return .unsupportedLanguage
        default: return .other
        }
    }

    /// Whether Private Cloud Compute has no requests left: asked before a long run starts, so it does not run into the limit
    /// half way.
    public static func isQuotaReached(for model: AdventureWriterModel) -> Bool {
        guard model == .privateCloud, #available(anyAppleOS 27.0, *) else { return false }
        return AdventureWriterModel.PrivateCloud.model.quotaUsage.isLimitReached
    }

    /// Whether every further request would fail the same way: the run stops.
    public var stopsTheRun: Bool {
        self != .other
    }

    public var errorDescription: String? {
        switch self {
        case .rateLimited:
            String(localized: "The model received too many requests. Wait a moment and try again.", bundle: .module)
        case .privateCloud:
            String(localized: "Private Cloud Compute cannot be used now. Try again later, or choose the on-device model.", bundle: .module)
        case .unsupportedLanguage:
            String(localized: "The model cannot write in this language. Choose another language or model.", bundle: .module)
        case .unavailable:
            String(localized: "The model is not available. Check Apple Intelligence in Settings.", bundle: .module)
        case .other:
            String(localized: "The model could not write this part.", bundle: .module)
        }
    }
}

#endif
