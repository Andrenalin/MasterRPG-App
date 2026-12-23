// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import FoundationModels
import os.log

/// What a picture of a PDF shows, as the on-device model sees it.
public enum PdfPictureKind: String, Sendable, CaseIterable, Equatable {
    /// A floor plan, dungeon map, battle map or map of a region.
    case map
    /// A drawing or painting of a creature, a monster or a person.
    case creature
    /// The stat block of a creature: a table of numbers and rules text.
    case statBlock
    /// A landscape, a building, an object, a scene, a handout.
    case illustration
    /// A logo, a frame, an ornament or anything else without a content of its own.
    case other

    /// The kind an answer of the model names, the word that stands first when it names several; `nil` when it names none.
    static func kind(fromAnswer answer: String) -> PdfPictureKind? {
        // Whole words only: "Plant" is no plan, and "no map" is no map.
        let text = answer.lowercased().split { !$0.isLetter }.map(String.init)
        let words: [([String], PdfPictureKind)] = [
            (["statblock"], .statBlock), (["stat", "block"], .statBlock),
            (["map"], .map), (["floor", "plan"], .map), (["floorplan"], .map), (["plan"], .map),
            (["creature"], .creature), (["monster"], .creature), (["character"], .creature), (["portrait"], .creature), (["person"], .creature),
            (["illustration"], .illustration), (["landscape"], .illustration), (["scene"], .illustration), (["building"], .illustration),
            (["handout"], .illustration), (["object"], .illustration),
            (["logo"], .other), (["ornament"], .other), (["frame"], .other), (["other"], .other)
        ]
        func matches(_ phrase: [String], at index: Int) -> Bool {
            guard index + phrase.count <= text.count else { return false }
            return zip(phrase, text[index...]).allSatisfy { wanted, word in word == wanted || word == wanted + "s" }
        }
        func isDenied(at index: Int) -> Bool {
            let before = text[..<index].suffix(2)
            return before.last == "no" || before.last == "not" || (before.first == "not" && ["a", "an"].contains(before.last))
        }
        // The first kind the answer names.
        for index in text.indices where !isDenied(at: index) {
            if let found = words.first(where: { matches($0.0, at: index) }) { return found.1 }
        }
        return nil
    }
}

/// Asks the on-device model what a picture of a PDF shows ("New Adventure from PDF", "New Map from PDF"): a map, a creature,
/// a stat block, an illustration. The text of the PDF and its labels find most maps; the model decides the pictures they
/// cannot (a drawing of a tower that sits next to the key of a level is no map) and finds the maps the text does not know.
///
/// Needs the image input of the Foundation Models on OS 27 and Apple Intelligence; without them nothing is classified and
/// the readers keep what the text and the labels say.
public struct PdfPictureClassifier: Sendable {
    public init() {}

    /// The model can look at pictures here.
    public static var isAvailable: Bool {
        guard #available(anyAppleOS 27.0, *) else { return false }
        return SystemLanguageModel.default.availability == .available
    }

    /// Most pictures asked about in one run: a book of hundreds of pictures is not worth minutes of the model.
    public static let maximumPictures = 60

    /// The kind of `image`; `nil` when the model does not answer with one (a refusal, an empty answer). Only a cancellation
    /// is thrown.
    public func kind(of image: CGImage) async throws -> PdfPictureKind? {
        guard #available(anyAppleOS 27.0, *) else { return nil }
        do {
            // The default guardrails refuse some harmless pictures of monsters; the permissive mode answers with text.
            let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
            let session = LanguageModelSession(model: model, instructions: Self.instructions)
            // The same picture gets the same answer: the maps of a PDF do not change from one import to the next.
            let response = try await session.respond(options: GenerationOptions(samplingMode: .greedy)) {
                Self.prompt
                Attachment(image)
            }
            return PdfPictureKind.kind(fromAnswer: response.content)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Picture classification failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    static let instructions = """
    You sort the pictures of a fantasy role-playing adventure book. You answer with one word only.
    """

    static let prompt = """
    What does this picture show? Answer with exactly one of these words:
    map (a floor plan, dungeon map, battle map or map of a region, seen from above, often with a grid),
    creature (a drawing or painting of a monster, a creature or a person),
    statblock (a table with the numbers and abilities of a game character),
    illustration (a landscape, a building, an object, a scene or a handout),
    other (a logo, a title banner or cover with large lettering, a frame, an ornament or a page background).
    """
}

// MARK: - Combining the answer with what the text says

/// What the answer of the model changes about the use of a picture. Pure, so it is tested.
enum AdventurePictureRefinement {
    /// The use of a picture after the model said what it shows.
    /// - Parameters:
    ///   - current: what the text, the labels and the place say.
    ///   - kind: what the model says.
    ///   - hasLevelName: a level name stands on the picture: it is the map of that level, whatever the model says.
    ///   - nextStandaloneMap: the index a map without a group of the text gets; counted up when it is used.
    static func use(
        current: AdventurePictureUse, kind: PdfPictureKind?, hasLevelName: Bool, nextStandaloneMap: inout Int
    ) -> AdventurePictureUse {
        guard let kind, !hasLevelName else { return current }
        switch (kind, current) {
        case (.map, .map):
            return current
        case (.map, _):
            // The model sees a map where the text has none: a map of its own.
            defer { nextStandaloneMap += 1 }
            return .map(map: nextStandaloneMap)
        case (.creature, .map), (.statBlock, .map), (.illustration, .map), (.other, .map):
            // Next to the key of a level, but no map: a drawing of the tower, a stat block, a logo.
            return .adventure
        case (.creature, _), (.statBlock, _), (.illustration, _), (.other, _):
            return current
        }
    }
}

public extension AdventurePdfPictures {
    /// `pictures` with what the on-device model says about each: the map the text and the labels did not find, no map where
    /// a drawing sits next to a level. Pictures that a level name labels stay maps. Without the model (`isAvailable`) the
    /// pictures come back as they are. The model looks at most `PdfPictureClassifier.maximumPictures` pictures, maps and
    /// characters first.
    /// - Parameter progress: told after each picture the model looked at (`AdventurePdfProgress.Step.classifyingPictures`).
    ///
    /// Decodes up to 60 pictures and works over the whole text, so it leaves the caller's actor.
    @concurrent
    static func refined(
        _ pictures: [AdventurePicture], text: AdventureText, classification: AdventureClassification,
        classifier: PdfPictureClassifier = PdfPictureClassifier(), progress: AdventurePdfProgressHandler? = nil
    ) async throws -> [AdventurePicture] {
        let classified = try await classified(pictures, classification: classification, classifier: classifier, progress: progress)
        // The maps are known now: a level whose numbers the labels did not place goes with the map that shows most of them…
        let claimed = AdventurePictureAssignment.claimingLevels(
            AdventurePictureAssignment.namingByUse(classified, in: text, classification: classification),
            in: text, classification: classification
        )
        // …and each is named by its level label, the title printed on it or the heading of its level.
        return AdventureMapNaming.apply(to: claimed, text: text, classification: classification)
    }

    private static func classified(
        _ pictures: [AdventurePicture], classification: AdventureClassification, classifier: PdfPictureClassifier,
        progress: AdventurePdfProgressHandler?
    ) async throws -> [AdventurePicture] {
        guard PdfPictureClassifier.isAvailable, !pictures.isEmpty else { return pictures }
        // Pictures the text is sure of (a level name on them) are not asked about.
        let order = pictures.indices.filter { pictures[$0].levelName == nil }.sorted { left, right in
            func rank(_ use: AdventurePictureUse) -> Int {
                switch use {
                case .map: 0
                case .character: 1
                case .adventure: 2
                }
            }
            return (rank(pictures[left].use), left) < (rank(pictures[right].use), right)
        }.prefix(PdfPictureClassifier.maximumPictures)
        var result = pictures
        var nextStandaloneMap = max(
            classification.maps.count,
            (pictures.compactMap { if case .map(let map) = $0.use { map + 1 } else { nil } }.max() ?? 0)
        )
        await progress?(AdventurePdfProgress(step: .classifyingPictures, completed: 0, total: order.count))
        for (done, index) in order.enumerated() {
            try Task.checkCancellation()
            if let image = PhotoAnalysisImage.decode(data: pictures[index].data),
               let kind = try await classifier.kind(of: image) {
                result[index].use = AdventurePictureRefinement.use(
                    current: pictures[index].use, kind: kind, hasLevelName: false, nextStandaloneMap: &nextStandaloneMap
                )
            }
            await progress?(AdventurePdfProgress(
                step: .classifyingPictures, completed: done + 1, total: order.count, page: pictures[index].page
            ))
        }
        return result
    }
}

#endif
