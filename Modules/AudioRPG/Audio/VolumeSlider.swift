// @copyright André Trettin

import SwiftUI

/// Shared volume slider used by the toolbar, mini/full player bars, and the
/// volume popover. Its label is always hidden (VoiceOver still reads it). Callers apply
/// their own layout (`.frame`, `.padding`, `.tint`) externally. See CODE_AUDIT_Audio §8.2.
///
/// The slider moves along `VolumeSliderScale`: the default volume sits at the middle tick,
/// the upper half is linear up to full volume, the lower half logarithmic down to silence.
struct VolumeSlider: View {
    @Binding var volume: Double
    var minIcon: String?
    var maxIcon: String?

    private let scale = VolumeSliderScale(defaultVolume: AudioPlayerModel.defaultVolume)

    var body: some View {
        #if os(tvOS)
        EmptyView()
        #else
        let position = Binding {
            scale.position(for: volume)
        } set: { newPosition in
            volume = scale.volume(for: scale.snapped(newPosition))
        }
        Group {
            #if os(visionOS)
            // visionOS restricts a slider with ticks to the tick values, so the single default
            // tick would pin the thumb to the middle. `scale.snapped` still pulls drags onto it.
            if let minIcon, let maxIcon {
                Slider(value: position, in: 0...1) {
                    Text("Volume", bundle: .module)
                } minimumValueLabel: {
                    Image(systemName: minIcon)
                } maximumValueLabel: {
                    Image(systemName: maxIcon)
                }
            } else {
                Slider(value: position, in: 0...1) {
                    Text("Volume", bundle: .module)
                }
            }
            #else
            if let minIcon, let maxIcon {
                Slider(value: position, in: 0...1) {
                    Text("Volume", bundle: .module)
                } minimumValueLabel: {
                    Image(systemName: minIcon)
                } maximumValueLabel: {
                    Image(systemName: maxIcon)
                } ticks: {
                    SliderTick(VolumeSliderScale.defaultPosition)
                }
            } else {
                Slider(value: position, in: 0...1) {
                    Text("Volume", bundle: .module)
                } ticks: {
                    SliderTick(VolumeSliderScale.defaultPosition)
                }
            }
            #endif
        }
        // The "Volume" label is for VoiceOver only; the slider never shows it.
        .labelsHidden()
        .accessibilityValue(Text(volume, format: .percent))
        #endif
    }
}

#Preview {
    @Previewable @State var volume = 0.5
    VStack(spacing: 24) {
        VolumeSlider(volume: $volume)
        VolumeSlider(volume: $volume, minIcon: "speaker", maxIcon: "speaker.wave.3")
    }
    .padding()
}

/// Shared variable-speaker-icon volume button used by the toolbar and the
/// volume popover trigger. See CODE_AUDIT_Audio §8.2.
struct VariableVolumeButton: View {
    let volume: Double
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text("Volume", bundle: .module)
            } icon: {
                Image(systemName: "volume.3", variableValue: volume)
                    .symbolRenderingMode(.hierarchical)
                    .symbolEffect(.bounce, value: volume)
            }
            .labelStyle(.iconOnly)
        }
    }
}

#Preview {
    VariableVolumeButton(volume: 0.5, action: {})
}
