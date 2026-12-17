// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import Observation

/// State of one photo analysis for the view: busy flag and error text.
@available(anyAppleOS 27.0, *)
@MainActor @Observable
final class PhotoSummaryAnalysisModel {

    var isAnalyzing = false
    var lastError: String?

    private let analyzer = PhotoSummaryAnalyzer()

    /// Analyzes `image`, or returns `nil` and sets `lastError`.
    func analyze(image: CGImage, outputLanguage: String) async -> PhotoSummaryAnalysis? {
        isAnalyzing = true
        lastError = nil
        defer { isAnalyzing = false }

        do {
            return try await analyzer.analyze(image: image, outputLanguage: outputLanguage)
        } catch is CancellationError {
            return nil
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func clearError() {
        lastError = nil
    }
}

#endif
