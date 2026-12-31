// @copyright André Trettin

import SwiftUI

/// The content of the popover with a place's name, the same in 2D and on the 3D table.
public struct MapPlaceCalloutContent: View {
    public init(title: String, isHidden: Bool, systemImage: String? = nil, action: (@MainActor () -> Void)?) {
        self.title = title
        self.isHidden = isHidden
        self.systemImage = systemImage
        self.action = action
    }

    let title: String
    let isHidden: Bool
    /// The symbol in place of the usual one, such as that of a map tile without a map.
    let systemImage: String?
    /// What a tap does; `nil` for a name that only shows.
    let action: (@MainActor () -> Void)?

    public var body: some View {
        Group {
            if let action {
                Button(action: action) {
                    MapPlaceCalloutLabel(title: title, isHidden: isHidden, isActionable: true, systemImage: systemImage)
                }
                .buttonStyle(.plain)
            } else {
                MapPlaceCalloutLabel(title: title, isHidden: isHidden, isActionable: false, systemImage: systemImage)
                    .accessibilityElement(children: .combine)
            }
        }
        .opacity(isHidden ? 0.75 : 1)
        .accessibilityValue(isHidden ? Text("Hidden from Players", bundle: .module) : Text(verbatim: ""))
    }
}

private struct MapPlaceCalloutLabel: View {
    let title: String
    let isHidden: Bool
    let isActionable: Bool
    let systemImage: String?

    var body: some View {
        Label {
            Text(verbatim: title)
                .lineLimit(1)
        } icon: {
            Image(systemName: systemImage ?? (isHidden ? "eye.slash" : isActionable ? "map" : "mappin"))
                .accessibilityHidden(true)
        }
        .font(.caption)
        .bold()
        .padding(MapPopoverLayout.contentInset)
        .contentShape(.rect)
    }
}
