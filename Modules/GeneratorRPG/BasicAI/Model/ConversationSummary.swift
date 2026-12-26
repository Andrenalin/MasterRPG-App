import Foundation
import FoundationModels

@Generable
public struct ConversationSummary: Sendable {
    @Guide(
        description:
            "A comprehensive summary of the conversation including the important context needed to continue it."
    )
    public let summary: String

    @Guide(description: "The key topics, themes, or tasks discussed in the conversation.")
    public let keyTopics: [String]

    @Guide(description: "User preferences, goals, or requests that should carry into future turns.")
    public let userPreferences: [String]

    public init(
        summary: String,
        keyTopics: [String],
        userPreferences: [String]
    ) {
        self.summary = summary
        self.keyTopics = keyTopics
        self.userPreferences = userPreferences
    }

    /// The layout of a summary that comes as text, added to the instructions.
    static let layout = """
    Answer in exactly this layout and nothing else:
    Summary: <what happened and what was made up so far, with the names>
    Topics: <the main topics, separated by commas>
    Preferences: <what the user wants from the answers, separated by commas, or ->
    """

    /// A summary read from a text answer in the form of `layout`; text without a label is part of the summary.
    init(answer: String) {
        var fields: [String: [String]] = [:]
        var current = "summary"
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            var line = rawLine.replacing("*", with: "").trimmingCharacters(in: .whitespaces)
            for label in ["summary", "topics", "preferences"] where line.lowercased().hasPrefix(label + ":") {
                current = label
                line = String(line.dropFirst(label.count + 1))
            }
            fields[current, default: []].append(line.trimmingCharacters(in: .whitespaces))
        }
        func list(_ label: String) -> [String] {
            (fields[label] ?? []).flatMap { $0.split(separator: ",") }
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -–—>•.")) }
                .filter { !$0.isEmpty }
        }
        self.init(
            summary: (fields["summary"] ?? []).filter { !$0.isEmpty }.joined(separator: " "),
            keyTopics: list("topics"),
            userPreferences: list("preferences")
        )
    }
}
