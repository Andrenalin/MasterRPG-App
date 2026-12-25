// @copyright André Trettin

#if !os(tvOS)

import Foundation
import FoundationModels
import GeneratorRPG

enum CharacterModelTextError: LocalizedError {
    case unreadable

    var errorDescription: String? {
        String(localized: "The model gave no usable answer.", bundle: .module)
    }
}

/// A plain text answer of a model. Plain text, not guided generation: only it runs under the permissive guardrails, and the
/// default ones turned down ordinary characters ("a grumpy dwarf healer").
enum CharacterModelText {
    static func answer(instructions: String, prompt: String, model: AdventureWriterModel, temperature: Double) async throws -> String {
        guard model.isAvailable else { throw CharacterRuleWriterError.unavailable }
        let session: LanguageModelSession
        switch model {
        case .privateCloud:
            guard #available(anyAppleOS 27.0, *) else { throw CharacterRuleWriterError.unavailable }
            session = LanguageModelSession(model: AdventureWriterModel.PrivateCloud.model, instructions: instructions)
        case .onDevice:
            session = LanguageModelSession(
                model: SystemLanguageModel(guardrails: .permissiveContentTransformations), instructions: instructions
            )
        }
        return try await session.respond(to: prompt, options: GenerationOptions(temperature: temperature)).content
    }

    /// The "Name: value" lines of an answer, list marks and Markdown cut.
    static func lines(of text: String) -> [(name: String, value: String)] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let cleaned = line.replacing("*", with: "").trimmingCharacters(in: .whitespaces)
                .trimmingPrefix { "-•#".contains($0) || $0.isWhitespace }
            guard let colon = cleaned.firstIndex(of: ":") else { return nil }
            let name = cleaned[..<colon].trimmingCharacters(in: .whitespaces)
            let value = cleaned[cleaned.index(after: colon)...]
                .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".\"<>")))
            return name.isEmpty || value.isEmpty ? nil : (name, value)
        }
    }
}

#endif
