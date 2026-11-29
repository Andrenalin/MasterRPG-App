// @copyright André Trettin

import AdventureRPG
import CoreRPG
import SwiftUI

enum ImportRoute {
    case importGame
}

extension ImportRoute: NavigationDestination {
    var body: some View {
        ImportRouteDestinationView(route: self)
    }
}

struct ImportRouteDestinationView: View {
    let route: ImportRoute

    @Environment(AdventureRootModel.self) private var root

    @AppStorage(GameStorageKeys.lastAdventureUUID, store: .standard)
    private var lastAdventureUUID: String = ""

    var body: some View {
        switch route {
        case .importGame:
            ImportProgressPanelView(importController: root.importControllable) { fileUrl in
                selectAdventureIfMatched(fileUrl: fileUrl)
            }
        }
    }

    // If exactly one local adventure matches the save game's name, make it the starting adventure.
    private func selectAdventureIfMatched(fileUrl: URL) {
        let itemControllable = root.itemControllable
        let names = itemControllable.itemDataModel.items.map { ($0, itemControllable.nameSync(itemId: $0)) }
        guard let adventureId = SaveGameImportController.adventureId(for: fileUrl, names: names) else { return }
        lastAdventureUUID = adventureId.uuidString
    }
}

/// Finds the Adventure an imported save game was saved from, by its file name. Out of the view
/// so it can be tested. See CODE_AUDIT_30 §8.2.
struct SaveGameImportController {
    /// A save game's filename is "<adventure title>-<yyyyMMdd>.gms" (see
    /// `ExportControllable.exportUrl`). The only Adventure with that title, or `nil`.
    static func adventureId(for fileUrl: URL, names: [(id: UUID, name: String)]) -> UUID? {
        guard let title = adventureTitle(from: fileUrl) else { return nil }
        // The file name holds the sanitized title ("Rise: Dawn" is saved as "Rise  Dawn"), so
        // the names are compared sanitized too; the raw names never matched such a title.
        let matches = names.filter {
            $0.name.sanitizedFileNameComponent.localizedCaseInsensitiveCompare(title) == .orderedSame
        }
        return matches.count == 1 ? matches.first?.id : nil
    }

    static func adventureTitle(from fileUrl: URL) -> String? {
        let base = fileUrl.deletingPathExtension().lastPathComponent
        guard let separatorIndex = base.lastIndex(of: "-") else { return nil }
        let datePart = base[base.index(after: separatorIndex)...]
        guard datePart.count == 8, datePart.allSatisfy(\.isNumber) else { return nil }
        let title = base[base.startIndex..<separatorIndex]
        return title.isEmpty ? nil : String(title)
    }
}

#Preview(traits: .mockData) {
    ImportRouteDestinationView(route: .importGame)
}
