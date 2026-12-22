// @copyright André Trettin

import Foundation

/// The language the generator's own words are written in: the names and descriptions it falls back to when no model writes them,
/// the labels in a room's entry ("Exits", "Inventory"), the floors. The app's language until a place asks for another one, as the
/// Adventure generator does: a story in German gets its rooms in German, whatever language the app speaks.
///
/// A task-local value, so the many places that resolve a string need no extra parameter. `String(localized:locale:)` only formats;
/// it does not pick the translation, so the words are looked up in the `lproj` bundle of the language.
enum MapGeneratorLanguage {
    /// The bundle the words are read from; the module's own (the app's language) unless a place asks for another.
    @TaskLocal static var bundle: Bundle = .module
    @TaskLocal static var locale: Locale = .current

    /// The words of `code` ("de"). A language the module has no words for gets English, not the app's language: the writer was
    /// told to write in that language, and a half-translated place is worse than an English one.
    static func bundle(forCode code: String) -> Bundle {
        for candidate in [code, "en"] {
            if let path = Bundle.module.path(forResource: candidate, ofType: "lproj"), let bundle = Bundle(path: path) {
                return bundle
            }
        }
        return .module
    }

    /// Runs `body` with the generator's words in the language of `code`; `nil` keeps the app's language.
    static func with<Result>(code: String?, _ body: () throws -> Result) rethrows -> Result {
        guard let code else { return try body() }
        return try $bundle.withValue(bundle(forCode: code)) {
            try $locale.withValue(Locale(identifier: code)) { try body() }
        }
    }

    /// Runs `body` with the generator's words in the language of `code`; `nil` keeps the app's language.
    static func withAsync<Result>(code: String?, _ body: () async throws -> Result) async rethrows -> Result {
        guard let code else { return try await body() }
        return try await $bundle.withValue(bundle(forCode: code)) {
            try await $locale.withValue(Locale(identifier: code)) { try await body() }
        }
    }

    /// The text of a resource, in the generator's language.
    static func string(_ resource: LocalizedStringResource) -> String {
        String(localized: resource.defaultValue, table: resource.table, bundle: bundle, locale: locale)
    }

    /// The text of an interpolated string, in the generator's language.
    static func text(_ value: String.LocalizationValue) -> String {
        String(localized: value, bundle: bundle, locale: locale)
    }
}
