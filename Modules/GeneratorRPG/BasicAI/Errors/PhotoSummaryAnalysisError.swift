// @copyright André Trettin

#if !os(tvOS)
import Foundation

/// Why a photo could not be analyzed.
public enum PhotoSummaryAnalysisError: LocalizedError, Equatable {
    /// The photo could not be read or decoded.
    case imageUnavailable
    /// The on-device model is not ready or cannot take images.
    case modelUnavailable
    case generationFailed(String)
    /// The on-device model answered with a refusal instead of a description.
    case declinedByModel

    public var errorDescription: String? {
        switch self {
        case .imageUnavailable:
            String(localized: "The photo could not be read.", bundle: .module)
        case .modelUnavailable:
            String(
                localized: "Apple Intelligence is not available. Photo analysis requires it.",
                bundle: .module
            )
        case .generationFailed(let details):
            String(localized: "Failed to analyze the photo: \(details)", bundle: .module)
        case .declinedByModel:
            String(localized: "The on-device model declined to describe this photo.", bundle: .module)
        }
    }
}

#endif
