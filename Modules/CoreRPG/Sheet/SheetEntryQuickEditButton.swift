// @copyright André Trettin

import SwiftUI

struct SheetEntryQuickEditButton: View {
    let rootModel: SheetRootModel
    let entryModel: SheetModel
    let parentModel: SheetModel
    let onlyIcon: Bool

    @Environment(\.navigator) private var navigator

    var body: some View {
        Button {
            if let entryDataEditable = rootModel.entryDataEditable(for: entryModel.source) {
                rootModel.editorModel.parentModel = parentModel
                navigator.navigate(to: entryDataEditable.quickEditorDestination(itemRowModel: entryModel.source))
            }
        } label: {
            Label {
                Text(Self.title(entry: entryModel, parent: parentModel))
            } icon: {
                Image(systemName: "table.badge.more")
                    .imageScale(.large)
                    .foregroundStyle(.foreground, .tint)
            }
            .applyIf(onlyIcon) {
                $0.labelStyle(.iconOnly)
            }
        }
        .borderLessTVButtonStyle()
    }

    /// The button's title, which VoiceOver reads for the icon-only button. It names the entry
    /// the editor opens: every entry's button named the sheet, so a row of them all read the
    /// same. See CODE_AUDIT_30 §8.5.
    static func title(entry: SheetModel, parent: SheetModel) -> String {
        String(localized: "Quick Editor for \(entry.name.withoutLink())", bundle: .module)
    }
}

#Preview("Quick Edit Entry") {
    SheetEntryQuickEditButton(
        rootModel: .fake,
        entryModel: SheetButtonPreviewData.entry,
        parentModel: SheetButtonPreviewData.parent,
        onlyIcon: false
    )
    .padding()
}
