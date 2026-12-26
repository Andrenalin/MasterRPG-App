// @copyright André Trettin

import Foundation
import FoundationModels

/// Where and why a game master rolls on a table, asked in a second, small generation after the
/// title, description and tags. The entries of a table rarely say where it is used ("mountains")
/// or what for ("travel"); asked for free tags the on-device model lists entry details instead
/// ("Snow, Wind, Visibility"). Asked these questions directly, it infers them. Each answer becomes
/// a tag (`TableSummaryAnalyzer.storedTags(_:context:title:outputLanguage:)`).
///
/// Rewording the main table prompt to ask for the same thing cost more fixtures than it fixed (see
/// `Docu/TABLE_EVAL_REPORT.md`), so the main generation stays as it is.
@Generable(description: "Where and why a game master uses an RPG table")
struct TableUseContext: Equatable, Sendable {
    @Guide(description: "The situation in play the table is rolled for, in one or two words in the output language.")
    var purpose: String

    @Guide(description: "The kind of landscape or place where the table is used, in one or two words in the output language. Infer it from the entries when they do not name it.")
    var place: String

    /// A closed list: as free text the model wrote "Märchen" or "Survival fantasy"; the list gives
    /// one fixed name per output language.
    @Guide(description: "The genre of the entries.")
    var genre: TableGenre

    /// Longest answer kept as a tag. A longer answer is a phrase, not a keyword.
    static let maximumTagCharacters = 30

    /// The answers usable as tags, in the order purpose, place, genre: trimmed, one to
    /// `GeneratedTagRules.maximumWordsPerTag` words and at most `maximumTagCharacters` long. The
    /// generic, banned-word and title checks are left to `GeneratedTagRules.cleaned(_:title:)`.
    /// - Parameter outputLanguage: the English name of the output language, for the genre's name.
    func tagCandidates(outputLanguage: String) -> [String] {
        [purpose, place, genre.name(in: outputLanguage)].compactMap { answer in
            let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let wordCount = trimmed.split(whereSeparator: \.isWhitespace).count
            guard (1...GeneratedTagRules.maximumWordsPerTag).contains(wordCount),
                  trimmed.count <= Self.maximumTagCharacters else {
                return nil
            }
            return trimmed
        }
    }
}

/// The genre of a table, a tag with a fixed name per output language.
@Generable
enum TableGenre: String, CaseIterable, Sendable, Equatable {
    case fantasy
    case scienceFiction
    case horror
    case cyberpunk
    case postApocalyptic
    case steampunk
    case western
    case superhero
    case historical
    case modern

    /// The tag of the genre in `outputLanguage` (the English name of an output language, as in
    /// `MapPlaceKind.languages`), English for a language without its own names.
    func name(in outputLanguage: String) -> String {
        let names = Self.names[self] ?? []
        let index = MapPlaceKind.languages.firstIndex(of: outputLanguage) ?? 0
        return names.indices.contains(index) ? names[index] : (names.first ?? rawValue)
    }

    /// The genre `text` names in English. The model copies the English words of a guide into tags
    /// of other languages ("post-apocalypse" in a German analysis).
    init?(english text: String) {
        switch text.lowercased().filter(\.isLetter) {
        case "postapocalypse", "postapocalyptic": self = .postApocalyptic
        case "sciencefiction", "scifi": self = .scienceFiction
        case "superhero", "superheroes": self = .superhero
        case "historical": self = .historical
        default: return nil
        }
    }

    /// In the order of `MapPlaceKind.languages`.
    private static let names: [TableGenre: [String]] = [
        .fantasy: ["Fantasy", "Fantasy", "Fantasy", "Fantasía", "Fantasy", "Fantasia", "Fantasy", "Fantasy", "ファンタジー"],
        .scienceFiction: ["Science fiction", "Science-Fiction", "Science-fiction", "Ciencia ficción", "Fantascienza", "Ficção científica", "Sciencefiction", "Science fiction", "SF"],
        .horror: ["Horror", "Horror", "Horreur", "Terror", "Horror", "Terror", "Horror", "Horror", "ホラー"],
        .cyberpunk: ["Cyberpunk", "Cyberpunk", "Cyberpunk", "Cyberpunk", "Cyberpunk", "Cyberpunk", "Cyberpunk", "Cyberpunk", "サイバーパンク"],
        .postApocalyptic: ["Post-apocalyptic", "Endzeit", "Post-apocalyptique", "Postapocalíptico", "Post-apocalittico", "Pós-apocalíptico", "Postapocalyptisch", "Postapokalipsa", "ポストアポカリプス"],
        .steampunk: ["Steampunk", "Steampunk", "Steampunk", "Steampunk", "Steampunk", "Steampunk", "Steampunk", "Steampunk", "スチームパンク"],
        .western: ["Western", "Western", "Western", "Western", "Western", "Faroeste", "Western", "Western", "西部劇"],
        .superhero: ["Superheroes", "Superhelden", "Super-héros", "Superhéroes", "Supereroi", "Super-heróis", "Superhelden", "Superbohaterowie", "スーパーヒーロー"],
        .historical: ["Historical", "Historisch", "Historique", "Histórico", "Storico", "Histórico", "Historisch", "Historyczny", "歴史"],
        .modern: ["Modern", "Gegenwart", "Contemporain", "Contemporáneo", "Contemporaneo", "Contemporâneo", "Hedendaags", "Współczesność", "現代"]
    ]
}
