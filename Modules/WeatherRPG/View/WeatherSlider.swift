// @copyright André Trettin

#if !os(tvOS)
import CoreRPG
import SwiftUI

/// A weather value slider that saves like `TextDoubleEditor`: once when a drag ends, and on
/// every change made without a drag (VoiceOver adjust, the keyboard's arrow keys), which the
/// sliders lost because they saved only at the end of a drag. See CODE_AUDIT_30 §5.32.
struct WeatherSlider: View {
    @Bindable var editModel: EditIdentifierModel<Double>
    /// One of the `WeatherLimits` ranges.
    let range: ClosedRange<Double>
    var step: Double?

    @State private var isSliding = false

    var body: some View {
        Group {
            if let step {
                Slider(value: $editModel.value, in: range, step: step, onEditingChanged: editingChanged)
            } else {
                Slider(value: $editModel.value, in: range, onEditingChanged: editingChanged)
            }
        }
        .onChange(of: editModel.value) {
            // Not the editor's own resets. See CODE_AUDIT_31 §5.43.
            if !isSliding { editModel.saveUserChange() }
        }
    }

    private func editingChanged(_ isEditing: Bool) {
        isSliding = isEditing
        if !isEditing { editModel.save() }
    }
}
#endif
