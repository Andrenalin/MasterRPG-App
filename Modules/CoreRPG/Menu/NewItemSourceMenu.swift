// @copyright André Trettin

import SwiftUI

#if !os(tvOS)
/// The "New From" submenu: every other way of a module to make an item, such as "New Map from PDF…".
/// A module without such a way gets no submenu.
struct NewItemSourceMenu: View {
    let action: NewItemSourceAction

    var body: some View {
        if action.isEnabled {
            Menu {
                ForEach(action.choices) { choice in
                    Button {
                        action(choice.id)
                    } label: {
                        Label {
                            Text(choice.title)
                        } icon: {
                            Image(systemName: choice.systemImage)
                        }
                    }
                }
            } label: {
                Label {
                    Text("New From", bundle: .module)
                } icon: {
                    Image(systemName: "doc.badge.plus")
                }
            }
        }
    }
}
#endif
