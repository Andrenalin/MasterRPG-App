// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// One line of the sheet index the model gets as context: the entry's title and the beginning of
/// its text, so that new entries fit the setting the sheet already describes.
enum SheetIndexLine {
    static let maximumSnippetCharacters = 120

    /// `- Title: first sentence of the text`, or `nil` for an entry without a title.
    static func line(name: String, content: String) -> String? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let snippet = snippet(of: content)
        return snippet.isEmpty ? "- \(title)" : "- \(title): \(snippet)"
    }

    /// The first sentence of `content`, at most `maximumSnippetCharacters` long.
    static func snippet(of content: String) -> String {
        let flat = content.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let sentence = flat.firstMatch(of: #/^.*?[.!?](?=\s|$)/#).map { String($0.output) } ?? flat
        guard sentence.count > maximumSnippetCharacters else { return sentence }
        return String(sentence.prefix(maximumSnippetCharacters)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

#endif
