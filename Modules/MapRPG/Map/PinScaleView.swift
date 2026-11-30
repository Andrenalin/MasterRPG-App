// @copyright André Trettin

import CoreRPG
import SwiftUI

struct PinScaleView: View {
    init(
        model: MapEditorSession,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.model = model
        self.onEditingChanged = onEditingChanged
    }

    @Bindable var model: MapEditorSession
    let onEditingChanged: (Bool) -> Void

    var body: some View {
        HStack {
#if !os(tvOS)
            Text("Pin Scale", bundle: .module)
                .foregroundStyle(.primary)
            Slider(
                value: $model.pinScale,
                in: MapEditorScaleRanges.pinScale,
                onEditingChanged: onEditingChanged
            ) {
                Text("Pin Scale", bundle: .module)
            }
            // A localized phrase, not a "×" glued to the number. See CODE_AUDIT_31 §8.5.
            .accessibilityValue(
                Text("\(Double(model.pinScale).formatted(.number.precision(.fractionLength(1)))) times", bundle: .module)
            )
            .labelsHidden()
#endif
        }
        .opacity(model.hideCloseButton ? 0 : 1)
        .allowsHitTesting(!model.hideCloseButton)
        .accessibilityHidden(model.hideCloseButton)
        .disabled(model.hideCloseButton)
    }
}

#Preview {
    @Previewable var model = MapEditorSession(
        map: .previewEmpty,
        image: AKImage(),
        photoDegrees: 0,
        containerSize: CGSize(width: 320, height: 240)
    )
    PinScaleView(model: model)
}
