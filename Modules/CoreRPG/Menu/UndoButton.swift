// @copyright André Trettin

import SwiftUI

struct UndoButton: View {
    let root: any ItemRootControllable

    var body: some View {
        Button {
            withAnimation { root.editControllable.undo() }
        } label: {
            Label {
                Text("Undo \(root.editControllable.undoTitle)", bundle: .module)
            } icon: {
                Image(systemName: "arrow.uturn.backward")
            }
        }
#if !os(tvOS)
        // Lowercase: an uppercase "Z" is Shift-Command-Z, the shortcut of Redo.
        // See CODE_AUDIT_30 §5.46.
        .keyboardShortcut("z", modifiers: [.command])
#endif
        .disabled(!root.editControllable.canUndo)
    }
}

#Preview { UndoButton(root: ItemRootController.fake) }
