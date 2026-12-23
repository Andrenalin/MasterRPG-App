// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// What the imports from a PDF do with things the library has already. One setting for all of them.
public enum PdfImportSettings {
    public static let reuseKey = "pdfImportReusesExisting"

    /// On until the user turns it off.
    public static var reusesExisting: Bool {
        UserDefaults.standard.object(forKey: reuseKey) as? Bool ?? true
    }
}

/// The switch for `PdfImportSettings.reusesExisting`, on the screen an import starts from.
public struct PdfImportReuseToggle: View {
    public init() {}

    @AppStorage(PdfImportSettings.reuseKey) private var reusesExisting = true

    public var body: some View {
        VStack(alignment: .leading) {
            Toggle(isOn: $reusesExisting) {
                Text("Reuse Existing Items", bundle: .module)
            }
            Text(
                "What is in the library with the same name and content is not made again. An item of the same name gets the entries it lacks; the others keep their text.",
                bundle: .module
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What the imports from a PDF make, as chosen on their start screens. Everything is made until a switch is turned off.
public enum PdfImportSelection: String, CaseIterable, Sendable {
    case adventureMaps = "adventurePdfImportMakesMaps"
    case adventureCharacters = "adventurePdfImportMakesCharacters"
    case adventureTables = "adventurePdfImportMakesTables"
    case ruleCharacters = "rulePdfImportMakesCharacters"
    case ruleTables = "rulePdfImportMakesTables"

    public var isOn: Bool {
        UserDefaults.standard.object(forKey: rawValue) as? Bool ?? true
    }
}

/// The switch for one `PdfImportSelection`. The title comes from the module of the import.
public struct PdfImportSelectionToggle: View {
    public init(_ selection: PdfImportSelection, title: Text) {
        _isOn = AppStorage(wrappedValue: true, selection.rawValue)
        self.title = title
    }

    @AppStorage private var isOn: Bool
    private let title: Text

    public var body: some View {
        Toggle(isOn: $isOn) {
            title
        }
    }
}

/// How an item an import used instead of making one is called, for the lists and alerts of the imports.
public enum PdfImportReuseText {
    /// "Already in your library" or "Added to an existing item"; `nil` for an item the import made.
    public static func badge(for origin: ImportOrigin) -> LocalizedStringResource? {
        switch origin {
        case .made: nil
        case .reused: LocalizedStringResource("Already in your library", bundle: .module)
        case .merged: LocalizedStringResource("Added to an existing item", bundle: .module)
        }
    }

    /// The lines that tell how many items were not made, empty when all of them were.
    public static func summary(of origins: [ImportOrigin]) -> String {
        let reused = origins.count { $0 == .reused }
        let merged = origins.count { !$0.additions.isEmpty }
        var lines: [String] = []
        if reused > 0 { lines.append(String(localized: "Already in your library and used as they are: \(reused).", bundle: .module)) }
        if merged > 0 { lines.append(String(localized: "Existing items that got new entries: \(merged).", bundle: .module)) }
        return lines.joined(separator: " ")
    }
}

#endif
