// @copyright André Trettin

#if !os(tvOS)
import CoreRPG
import SwiftUI

/// The row button that adds Characters. On macOS it opens the Characters window, like the game
/// setup does; the Characters are dragged from there onto the list (`tablePlayersDrop`).
/// Elsewhere it starts the picker in the panel; on visionOS the list takes drops from the
/// Characters window as well.
struct TablePlayersAddButton: View {
    let model: TablePlayersModel
    let title: Text

#if os(macOS)
    @Environment(ScenesManager.self) private var scenesManager
#endif

    var body: some View {
        Button(action: open) {
            Label {
                VStack(alignment: .leading) {
                    title
#if os(macOS)
                    Text("Drag Characters from the Characters window onto this list.", bundle: .module)
                        .font(.caption)
                        .foregroundStyle(.secondary)
#endif
                }
            } icon: {
                Image(systemName: "person.badge.plus")
            }
        }
    }

    private func open() {
#if os(macOS)
        scenesManager.openWindow(SceneId.sceneId(for: .value))
#else
        model.startPicking()
#endif
    }
}

extension View {
    /// Adds the Characters dropped onto this view to the table (macOS: dragged from the
    /// Characters window).
    func tablePlayersDrop(model: TablePlayersModel) -> some View {
        dropDestination(for: .value) { _, itemId, _ in
            model.add(characterIds: [itemId])
        }
    }
}

#endif
