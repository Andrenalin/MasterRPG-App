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

/// Opens what the note of an entry is about, for the sheet of one item. A value compared by that item, so the screen
/// around the sheet can set it on every pass without the rows counting it as a change.
public struct SheetEntryNoteAction: Equatable {
    public init(itemId: UUID, perform: @escaping @MainActor (ItemRowModel) -> Void) {
        self.itemId = itemId
        self.perform = perform
    }

    /// The item whose entries the action opens. The handler may capture only what stays the same for it.
    public let itemId: UUID
    private let perform: @MainActor (ItemRowModel) -> Void

    @MainActor
    public func callAsFunction(_ entry: ItemRowModel) {
        perform(entry)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.itemId == rhs.itemId
    }
}

/// The note under an entry. It is a button when the screen around the sheet can open it.
struct SheetEntryNoteRowView: View {
    let entryModel: SheetModel

    @Environment(\.sheetEntryNoteAction) private var action

    var body: some View {
        if let note = entryModel.note {
            // The action is about the item the sheet shows, not about one that is unfolded in it.
            if let action, action.itemId == entryModel.source.itemId {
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
