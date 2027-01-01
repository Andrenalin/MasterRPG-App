// @copyright André Trettin

import SwiftUI

/// The level, body height and sight of a Character, in the Character's view. macOS shows them compact, as a column of
/// labels with their controls next to it.
public struct ItemHeaderEditorTraitsSection: View {
    /// With `onLevelUp` raising the level asks whether to level up or only change the number.
    public init(traits: Binding<CharacterTraits>, onLevelUp: (@MainActor () -> Void)? = nil) {
        _traits = traits
        self.onLevelUp = onLevelUp
    }

    // Scaled with Dynamic Type instead of fixed points. See CODE_AUDIT_29 §8.7.
    @ScaledMetric private var spacing6: CGFloat = 6
    @Binding var traits: CharacterTraits
    private let onLevelUp: (@MainActor () -> Void)?

    public var body: some View {
        VStack(alignment: .leading, spacing: spacing6) {
            Divider()
#if os(macOS)
            Form {
                LabeledContent {
                    HStack {
                        Text(traits.level, format: .number)
                            .accessibilityHidden(true)
                        ItemHeaderEditorLevelStepper(level: $traits.level, onLevelUp: onLevelUp)
                            .labelsHidden()
                    }
                } label: {
                    Text("Level", bundle: .module)
                }
                LabeledContent {
                    VStack(alignment: .leading, spacing: spacing6) {
                        ItemHeaderEditorVisionPicker(vision: $traits.vision)
                            .fixedSize()
                        ItemHeaderEditorVisionExplanation(vision: traits.vision)
                    }
                } label: {
                    Text("Vision", bundle: .module)
                }
                Divider()
                LabeledContent {
                    ItemHeaderEditorBodyHeight(bodyHeight: $traits.bodyHeight)
                } label: {
                    Text("Body Height", bundle: .module)
                }
            }
            .formStyle(.columns)
#else
#if os(tvOS)
            LabeledContent {
                TextField(value: $traits.level, format: .number) {
                    Text("Level", bundle: .module)
                }
            } label: {
                Text("Level", bundle: .module)
            }
#else
            ItemHeaderEditorLevelStepper(level: $traits.level, onLevelUp: onLevelUp)
#endif
            LabeledContent {
                ItemHeaderEditorVisionPicker(vision: $traits.vision)
                    .fixedSize()
            } label: {
                Text("Vision", bundle: .module)
            }
            ItemHeaderEditorVisionExplanation(vision: traits.vision)
            Divider()
            ItemHeaderEditorBodyHeight(bodyHeight: $traits.bodyHeight)
#endif
            Divider()
        }
    }
}

private struct ItemHeaderEditorVisionPicker: View {
    @Binding var vision: CharacterVision

    var body: some View {
        Picker(selection: $vision) {
            ForEach(CharacterVision.allCases) { vision in
                Text(vision.shortTitle).tag(vision)
            }
        } label: {
            Text("Vision", bundle: .module)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

private struct ItemHeaderEditorVisionExplanation: View {
    let vision: CharacterVision

    var body: some View {
        Text(vision.explanation)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if !os(tvOS)
/// The level's stepper. With `onLevelUp` "+" asks first: a level-up runs its Rule, or only the number changes.
private struct ItemHeaderEditorLevelStepper: View {
    @Binding var level: Int
    let onLevelUp: (@MainActor () -> Void)?

    @State private var isAsking = false

    private var next: Int {
        min(level + 1, CharacterTraits.levelRange.upperBound)
    }

    var body: some View {
        if let onLevelUp {
            Stepper {
                Text("Level \(level)", bundle: .module)
            } onIncrement: {
                if level < CharacterTraits.levelRange.upperBound { isAsking = true }
            } onDecrement: {
                level = max(level - 1, CharacterTraits.levelRange.lowerBound)
            }
            .confirmationDialog(Text("Raise to level \(next)?", bundle: .module), isPresented: $isAsking, titleVisibility: .visible) {
                Button(action: onLevelUp) {
                    Text("Level Up…", bundle: .module)
                }
                Button {
                    level = next
                } label: {
                    Text("Only Change the Level", bundle: .module)
                }
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
            }
        } else {
            Stepper(value: $level, in: CharacterTraits.levelRange) {
                Text("Level \(level)", bundle: .module)
            }
        }
    }
}
#endif
