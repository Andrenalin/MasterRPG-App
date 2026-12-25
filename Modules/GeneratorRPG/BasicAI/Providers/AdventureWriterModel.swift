// @copyright André Trettin

#if !os(tvOS)

import Foundation
import FoundationModels

/// Which language model writes an adventure. The game master chooses: the on-device model is private and free but small, the
/// Private Cloud Compute model is much better with long outlines. There is no silent switch from one to the other.
public enum AdventureWriterModel: Int, Sendable, Equatable, CaseIterable, Identifiable {
    case onDevice
    case privateCloud

    public var id: Int { rawValue }

    public var isAvailable: Bool {
        switch self {
        case .onDevice:
            SystemLanguageModel.default.availability == .available
        case .privateCloud:
            Self.isPrivateCloudAvailable
        }
    }

    /// The models this device can use.
    public static var available: [AdventureWriterModel] {
        allCases.filter(\.isAvailable)
    }

    static var isPrivateCloudAvailable: Bool {
        if #available(anyAppleOS 27.0, *) {
            return PrivateCloud.model.availability == .available
        }
        return false
    }

    /// The one Private Cloud Compute model of the app: making one starts an authentication and readiness check, so it is
    /// made once and shared by every writer and availability check.
    @available(anyAppleOS 27.0, *)
    public enum PrivateCloud {
        public static let model = PrivateCloudComputeLanguageModel()
    }

    /// The name of the model in pickers.
    public var title: LocalizedStringResource {
        switch self {
        case .onDevice: LocalizedStringResource("On Device", bundle: .module)
        case .privateCloud: LocalizedStringResource("Private Cloud Compute", bundle: .module)
        }
    }

    /// Whether the model writes `language`. A check that cannot be made (Private Cloud Compute out of reach) counts as yes:
    /// the request then says what is wrong.
    public func supports(_ language: OutputLanguage) async -> Bool {
        switch self {
        case .onDevice:
            return SystemLanguageModel.default.supportsLocale(language.locale)
        case .privateCloud:
            guard #available(anyAppleOS 27.0, *) else { return false }
            return (try? await PrivateCloud.model.supportsLocale(language.locale)) ?? true
        }
    }

    /// The check a writer makes before its first request: the model is there and writes the language of the prompts
    /// ("German"). Throws `AdventureWriterError.unavailable` or `AdventureWriterFailure.unsupportedLanguage`.
    public func check(languageNamed englishName: String) async throws {
        guard isAvailable else { throw AdventureWriterError.unavailable }
        if let language = OutputLanguage.named(englishName), !(await supports(language)) {
            throw AdventureWriterFailure.unsupportedLanguage
        }
    }

    /// Rooms per request. The small on-device model loses track of more.
    var roomsPerRequest: Int {
        switch self {
        case .onDevice: 5
        case .privateCloud: 12
        }
    }

    /// Creatures offered to the model with one request.
    public var candidatesPerRequest: Int {
        switch self {
        case .onDevice: 16
        case .privateCloud: 40
        }
    }

    /// One answer in plain text. Throws `CancellationError` when the task is cancelled, `AdventureWriterError.unavailable` when
    /// the model cannot be used, and the model's own error otherwise.
    func respond(instructions: String, prompt: String, temperature: Double = 0.8) async throws -> String {
        try Task.checkCancellation()
        switch self {
        case .onDevice:
            guard isAvailable else { throw AdventureWriterError.unavailable }
            // Permissive: a crypt or a cult reads as "sensitive" to the default guardrails, and this is plain text for a game.
            let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
            let session = LanguageModelSession(model: model, instructions: instructions)
            return try await session.respond(to: prompt, options: GenerationOptions(temperature: temperature)).content
        case .privateCloud:
            guard #available(anyAppleOS 27.0, *) else { throw AdventureWriterError.unavailable }
            let model = PrivateCloud.model
            guard model.availability == .available else { throw AdventureWriterError.unavailable }
            let session = LanguageModelSession(model: model, instructions: instructions)
            return try await session.respond(to: prompt, options: GenerationOptions(temperature: temperature)).content
        }
    }
}

public enum AdventureWriterError: Error, Equatable, Sendable {
    /// The chosen model cannot be used on this device now.
    case unavailable
    /// The model answered, but nothing in the answer could be used.
    case nothingUsable
}

/// Reading the plain-text answers of the adventure writers.
enum AdventureAnswerText {
    /// The line without markdown emphasis and without a list bullet.
    static func cleanedLine(_ line: Substring) -> String {
        var text = line.replacing("*", with: "").replacing("`", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = text.first, "-•–—#>".contains(first), text.dropFirst().first == " " {
            text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// The text after "label:" when the line starts with that label (any case), else `nil`.
    static func value(of line: String, label: String) -> String? {
        guard let colon = line.firstIndex(of: ":"),
              line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == label.lowercased() else { return nil }
        return String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The field without quotes and brackets around it.
    static func field(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”„<>"))
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A field that means "nothing": empty, a dash or "none".
    static func isNothing(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: "-–—. ")).lowercased()
        return trimmed.isEmpty || ["none", "nothing", "n/a", "keine", "keiner", "nichts"].contains(trimmed)
    }

    static func capitalizingFirstLetter(_ text: String) -> String {
        text.prefix(1).localizedUppercase + text.dropFirst()
    }

    /// The "label: value" lines of an answer, by label; the on-device model writes "label – value" too. A line without a label
    /// belongs to the field before it; the first field of a label counts.
    static func fields(in answer: String, labels: [String]) -> [String: String] {
        var fields: [String: String] = [:]
        var current: String?
        // Longest first, so that "Road success" is not read as "Road".
        let ordered = labels.sorted { $0.count > $1.count }
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            let line = cleanedLine(rawLine)
            var found: (label: String, value: String)?
            for label in ordered where line.lowercased().hasPrefix(label.lowercased()) {
                let rest = line.dropFirst(label.count).drop { $0 == " " }
                // A label alone on its line has its text below it.
                guard let separator = rest.first else {
                    found = (label, "")
                    break
                }
                guard ":–—-".contains(separator) else { continue }
                found = (label, rest.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines))
                break
            }
            if let found {
                current = fields[found.label] == nil ? found.label : nil
                if let current { fields[current] = found.value }
            } else if let current, !line.isEmpty {
                fields[current, default: ""] += " " + line
            }
        }
        return fields
    }

    /// A field as a sentence of the story: `nil` when it says nothing or is longer than `limit`. Only marks around the whole
    /// field are taken off: what somebody says inside the sentence keeps its quotes.
    static func sentence(_ value: String?, limit: Int = 700) -> String? {
        guard let value else { return nil }
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let marks = CharacterSet(charactersIn: "\"“”„<>")
        func isMark(_ character: Character?) -> Bool { character?.unicodeScalars.allSatisfy(marks.contains) == true }
        if text.count > 1, isMark(text.first), isMark(text.last), !text.dropFirst().dropLast().contains(where: { isMark($0) }) {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !isNothing(text), text.count <= limit else { return nil }
        return capitalizingFirstLetter(text)
    }

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}

#endif
