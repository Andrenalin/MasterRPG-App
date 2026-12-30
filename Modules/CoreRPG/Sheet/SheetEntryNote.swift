// @copyright André Trettin

import SwiftUI

/// What an entry does besides showing its text, in one line under it, such as the step of a Rule.
/// A module sets it on the sheets of its editor.
public struct SheetEntryNote: Equatable, Sendable {
    public init(systemImage: String, kind: String, text: String) {
        self.systemImage = systemImage
        self.kind = kind
        self.text = text
    }

    public let systemImage: String
    /// The name of the icon, for VoiceOver.
    public let kind: String
    public let text: String
}

/// The note under an entry. It is a button when the screen around the sheet can open it.
struct SheetEntryNoteRowView: View {
    let entryModel: SheetModel

    @Environment(\.sheetEntryNoteAction) private var action
    @Environment(\.sheetRootItemId) private var rootItemId

    var body: some View {
        if let note = entryModel.note {
            // The action is about the item the sheet shows, not about one that is unfolded in it.
            if let action, rootItemId == nil || rootItemId == entryModel.source.itemId {
                Button {
                    action(entryModel.source)
                } label: {
                    SheetEntryNoteLabel(note: note)
                        .minimumHitArea()
                }
                .buttonStyle(.borderless)
            } else {
                SheetEntryNoteLabel(note: note)
            }
        }
    }
}

private struct SheetEntryNoteLabel: View {
    let note: SheetEntryNote

    var body: some View {
        Label {
            Text(verbatim: note.text)
                .multilineTextAlignment(.leading)
        } icon: {
            Image(systemName: note.systemImage)
                .accessibilityLabel(Text(verbatim: note.kind))
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
