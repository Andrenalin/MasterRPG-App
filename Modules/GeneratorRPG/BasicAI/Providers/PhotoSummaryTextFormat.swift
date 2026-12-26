// @copyright André Trettin

import Foundation

/// The plain-text answer format of the on-device photo analysis.
///
/// The on-device guardrails block many ordinary RPG portraits (an old pirate with a sabre, a
/// bearded man with glasses) whatever the prompt says, see `PhotoGuardrailProbeTests`. Only
/// `.permissiveContentTransformations` lets them through, and that mode applies to `String`
/// responses only, not to guided generation. So the model answers in four labelled lines and this
/// type reads them back into a `PhotoSummaryAnalysis`.
///
/// The fourth line names the subject: asked for tags alone, the model writes "Fisherman" for the
/// old man with the white beard that its own description names, asked for the subject it writes
/// "White beard, Man". It comes last, so a label that is not recognized stays out of the
/// description.
enum PhotoSummaryTextFormat {

    /// The answer layout the prompt asks for.
    static let layout = """
    Title: <a title of 2 to 5 words that names the main subject>
    Description: <what is visible, in 2 to 3 sentences>
    Tags: <\(GeneratedTagRules.countText) tags, separated by commas>
    Subject: <two words: an adjective for its most striking feature, then a noun for who or what it is>
    """

    private enum Field {
        case title, summary, tags, subject
    }

    /// Labels the model writes, in English as asked, or translated into the output language.
    private static let labels: [(label: String, field: Field)] = [
        ("title", .title), ("titel", .title), ("titre", .title), ("título", .title), ("titolo", .title),
        ("description", .summary), ("beschreibung", .summary), ("descripción", .summary), ("descrizione", .summary),
        ("tags", .tags), ("schlagwörter", .tags), ("schlagworte", .tags), ("stichwörter", .tags),
        ("étiquettes", .tags), ("etiquetas", .tags), ("keywords", .tags),
        // Portuguese, Dutch, Polish and Japanese answers went unparsed. See CODE_AUDIT_31 §5.50.
        ("descrição", .summary), ("palavras-chave", .tags),
        ("beschrijving", .summary), ("trefwoorden", .tags),
        ("tytuł", .title), ("opis", .summary), ("tagi", .tags), ("słowa kluczowe", .tags),
        ("タイトル", .title), ("説明", .summary), ("タグ", .tags), ("キーワード", .tags),
        ("subject", .subject), ("subjekt", .subject), ("motiv", .subject), ("sujet", .subject), ("sujeto", .subject),
        ("soggetto", .subject), ("assunto", .subject), ("onderwerp", .subject), ("temat", .subject), ("主題", .subject), ("被写体", .subject)
    ]

    /// The analysis in `text`, or `nil` when the description or the tags are missing, which is
    /// how a refusal ("Sorry, I can't help with that.") reads.
    static func analysis(from text: String) -> PhotoSummaryAnalysis? {
        var values: [Field: String] = [:]
        var current: Field?
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = cleanedLine(String(rawLine))
            guard !line.isEmpty else {
                continue
            }
            if let (field, value) = labelled(line) {
                current = field
                values[field] = value
            } else if let field = current, field == .title || field == .summary {
                // A description the model wrapped over several lines.
                values[field] = [values[field], line].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            }
        }
        let summary = values[.summary]?.trimmingCharacters(in: .whitespaces) ?? ""
        let tags = values[.tags].map(splitTags) ?? []
        guard !summary.isEmpty, !tags.isEmpty else {
            return nil
        }
        return PhotoSummaryAnalysis(
            title: values[.title].map(unquoted) ?? "",
            summary: summary,
            tags: self.tags(tags, adding: values[.subject])
        )
    }

    /// `tags` with up to two phrases of `subject` after the kind of picture, without the tags a
    /// phrase already says ("Man" beside "Old Man"). "White beard, Man" gives both, "alter,
    /// Seemann" one of the two words. A phrase of more than three words, one that a tag already
    /// says and the words for a figure as such add nothing. The generic tags of photos
    /// (`PhotoSummaryAnalysis.genericTags`) go first, while enough tags remain, so they do not take
    /// the place of a tag that says something.
    static func tags(_ tags: [String], adding subject: String?) -> [String] {
        let specific = tags.filter { tag in
            !PhotoSummaryAnalysis.genericTags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        }
        var result = specific.count >= GeneratedTagRules.countRange.lowerBound ? specific : tags
        guard let subject else { return result }
        var position = min(1, result.count)
        for phrase in phrases(ofSubject: subject).prefix(2) {
            let phraseWords = words(of: phrase)
            guard !result.contains(where: { phraseWords.isSubset(of: words(of: $0)) }) else { continue }
            let before = result.prefix(position).filter { words(of: $0).isSubset(of: phraseWords) }.count
            result.removeAll { words(of: $0).isSubset(of: phraseWords) }
            position -= before
            result.insert(phrase, at: min(position, result.count))
            position += 1
        }
        return result
    }

    // MARK: - Private

    /// What separates the parts of a subject, in the offered languages.
    private static let subjectBreaks = [",", ";", "、", "，", "(", " with ", " mit ", " avec ", " con ", " com ", " met "]

    /// Words for a figure as such, which the instructions use and which tell no picture apart.
    private static let emptySubjects: Set<String> = [
        "figure", "figur", "character", "charakter", "fictional character", "fictional figure", "fiktiver charakter",
        "fiktive figur", "person", "mensch", "human"
    ]

    private static func phrases(ofSubject subject: String) -> [String] {
        var parts = [unquoted(subject)]
        for separator in subjectBreaks {
            parts = parts.flatMap { $0.replacingOccurrences(of: separator, with: "\n", options: .caseInsensitive).split(separator: "\n").map(String.init) }
        }
        parts = parts.map { unquoted($0.trimmingCharacters(in: CharacterSet(charactersIn: ".) "))) }.filter { !$0.isEmpty }
        // "alter, Seemann": a small first letter is an adjective, which belongs to what follows.
        if parts.count > 1, parts[0].first?.isLowercase == true, !parts[0].contains(" ") {
            parts.replaceSubrange(0...1, with: [parts[0] + " " + parts[1]])
        }
        return parts.compactMap { part in
            guard part.split(separator: " ").count <= GeneratedTagRules.maximumWordsPerTag,
                  !emptySubjects.contains(part.lowercased()),
                  let first = part.first else {
                return nil
            }
            return first.uppercased() + part.dropFirst()
        }
    }

    private static func words(of text: String) -> Set<String> {
        Set(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split(separator: " ").map(String.init))
    }

    /// Without markdown bold, list bullets and surrounding spaces.
    private static func cleanedLine(_ line: String) -> String {
        var result = line.replacing("**", with: "").trimmingCharacters(in: .whitespaces)
        while let first = result.first, "-*•#".contains(first) {
            result = String(result.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    private static func labelled(_ line: String) -> (Field, String)? {
        // The full-width colon of a Japanese answer counts too.
        guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else {
            return nil
        }
        let label = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        guard let field = labels.first(where: { $0.label == label })?.field else {
            return nil
        }
        return (field, String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
    }

    private static func splitTags(_ value: String) -> [String] {
        value.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "、" || $0 == "，" })
            .map { unquoted(String($0)).trimmingCharacters(in: CharacterSet(charactersIn: ".#")) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func unquoted(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”„'«»"))
            .trimmingCharacters(in: .whitespaces)
    }
}
