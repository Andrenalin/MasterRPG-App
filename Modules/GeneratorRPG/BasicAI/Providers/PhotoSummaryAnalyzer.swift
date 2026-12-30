// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import FoundationModels
import ImageIO

/// Analyzes one photo with Foundation Models image input, on device only: a photo never leaves
/// the device.
@available(anyAppleOS 27.0, *)
@available(tvOS, unavailable)
public struct PhotoSummaryAnalyzer: Sendable {

    private let instructions: String

    public init() {
        instructions = Self.defaultInstructions
    }

    init(instructions: String) {
        self.instructions = instructions
    }

    public func analyze(image: CGImage, outputLanguage: String = "English") async throws -> PhotoSummaryAnalysis {
        let model = SystemLanguageModel.default
        guard model.availability == .available, model.capabilities.contains(.vision) else {
            throw PhotoSummaryAnalysisError.modelUnavailable
        }
        let activeInstructions = instructions
            + "\nIMPORTANT: All output must be written in \(outputLanguage), regardless of the input language."
        do {
            let analysis = try await respondOnDevice(
                instructions: activeInstructions,
                image: image,
                outputLanguage: outputLanguage
            )
            // The model answers in English now and then whatever it is told: checked in code, translated when it did.
            let written = try await PhotoSummaryLanguage.conformed(analysis, to: outputLanguage)
            return PhotoSummaryAnalysis(
                title: written.title,
                summary: written.summary,
                tags: PhotoSummaryLanguage.withLocalKindWords(written.tags, language: outputLanguage)
            )
        } catch {
            throw Self.mapped(error)
        }
    }

    // MARK: - Private

    /// The on-device answer as four text lines under `.permissiveContentTransformations`.
    ///
    /// The default guardrails block ordinary RPG portraits (a pirate with a sabre, a bearded man
    /// with glasses) for every prompt, and the permissive mode only covers `String` responses, so
    /// guided generation is not used here. See `PhotoSummaryTextFormat`.
    private func respondOnDevice(
        instructions: String,
        image: CGImage,
        outputLanguage: String
    ) async throws -> PhotoSummaryAnalysis {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        let response = try await session.respond {
            Self.textPrompt(outputLanguage: outputLanguage)
            Attachment(image)
        }
        guard let analysis = PhotoSummaryTextFormat.analysis(from: response.content) else {
            throw PhotoSummaryAnalysisError.declinedByModel
        }
        return PhotoSummaryAnalysis(
            title: analysis.title,
            summary: analysis.summary,
            tags: Self.storedTags(analysis.tags, title: analysis.title)
        )
    }

    /// `tags` without the one that only repeats a one-word title ("Magier" titled "Magier"), as
    /// long as the minimum count remains.
    static func storedTags(_ tags: [String], title: String) -> [String] {
        // The code-enforced rules of every generated tag list. See CODE_AUDIT_30 §5.42.
        Self.tags(GeneratedTagRules.cleaned(tags, title: title), withoutTitle: title)
    }

    static func tags(_ tags: [String], withoutTitle title: String) -> [String] {
        let key = { (text: String) in
            text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let titleKey = key(title)
        let remaining = tags.filter { key($0) != titleKey }
        return remaining.count >= GeneratedTagRules.countRange.lowerBound ? remaining : tags
    }

    /// The prompt: four labelled lines.
    static func textPrompt(outputLanguage: String) -> String {
        """
        Write a catalogue entry for this picture. Answer in exactly four lines:
        \(PhotoSummaryTextFormat.layout)
        Keep the labels Title, Description, Tags and Subject in English, but write the title, the \
        description, every tag and the subject in \(outputLanguage).
        """
    }

    private static func mapped(_ error: any Error) -> any Error {
        if error is CancellationError || error is PhotoSummaryAnalysisError {
            return error
        }
        return PhotoSummaryAnalysisError.generationFailed(error.localizedDescription)
    }

    /// Character portraits are the most common photos, and their description and tags feed
    /// `CharacterSummaryAnalyzer`, so a figure is described as a fictional character.
    private static let defaultInstructions = """
    You write catalogue entries for fantasy artwork: painted or drawn pictures of fictional \
    characters, creatures, places, items, maps, handouts and scenes.
    Provide a title of 2 to 5 words, a concise description and tags. Describe only what is visible, \
    neutrally and without judging. Do not invent names.
    When the picture shows a figure, describe it as a fictional character: its fantasy folk (for \
    example human, dwarf, elf, halfling, orc), its apparent age, its hair or beard, its apparent \
    role or profession, its clothing, equipment and notable features, and the setting.
    Tags are \(GeneratedTagRules.countText) short keywords that tell this picture apart from other \
    pictures. The first tag says what kind of picture it is (for example Portrait, Character, \
    Landscape, Map, Creature, Item); a wide view of a place is a Landscape even when small \
    figures stand in it. The others name the main subject and specific things you can see: for a \
    figure its role, its age or beard and what it wears or holds; otherwise creatures, places or \
    mood. \(GeneratedTagRules.rules(extraGenericTags: PhotoSummaryAnalysis.genericTags))
    """
}

// MARK: - Image decoding

/// Decodes photo bytes into a bounded `CGImage` for the analysis.
public enum PhotoAnalysisImage {
    /// Downsampled image with its longest side at most `maximumPixelSize`, upright according to
    /// its EXIF orientation. `nil` when the bytes are not an image.
    public static func decode(
        data: Data,
        maximumPixelSize: Int = PhotoSummaryAnalyzerConstants.maximumPixelSize
    ) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return thumbnail(from: source, maximumPixelSize: maximumPixelSize)
    }

    public static func decode(
        url: URL,
        maximumPixelSize: Int = PhotoSummaryAnalyzerConstants.maximumPixelSize
    ) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        return thumbnail(from: source, maximumPixelSize: maximumPixelSize)
    }

    /// A copy of `image` with its longest side at most `maximumPixelSize`; the image itself when it
    /// is already small enough.
    public static func downsampled(
        _ image: CGImage,
        maximumPixelSize: Int = PhotoSummaryAnalyzerConstants.maximumPixelSize
    ) -> CGImage? {
        let longestSide = max(image.width, image.height)
        guard longestSide > maximumPixelSize else {
            return image
        }
        let scale = Double(maximumPixelSize) / Double(longestSide)
        let width = max(Int((Double(image.width) * scale).rounded()), 1)
        let height = max(Int((Double(image.height) * scale).rounded()), 1)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Goes through the shared downsampler so an image whose header declares more than the pixel
    /// limits is rejected before anything is decoded. See CODE_AUDIT §6.2.
    private static func thumbnail(from source: CGImageSource, maximumPixelSize: Int) -> CGImage? {
        ImageDownsampler.downsampledImage(from: source, maxPixelSize: CGFloat(maximumPixelSize))
    }
}

/// Constants that do not need the OS 27 analyzer, so image decoding stays available everywhere.
public enum PhotoSummaryAnalyzerConstants {
    /// Longest side sent to a model. The on-device context window is small and the photo only
    /// needs to be recognizable, not sharp.
    public static let maximumPixelSize = 1280
}

#endif
