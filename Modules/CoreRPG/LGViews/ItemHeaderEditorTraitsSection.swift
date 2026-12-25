// @copyright André Trettin

import SwiftUI

/// The level and body height of a Character, in the header editor and in the Character's view.
public struct ItemHeaderEditorTraitsSection: View {
    public init(traits: Binding<CharacterTraits>) {
        _traits = traits
    }

    // Scaled with Dynamic Type instead of fixed points. See CODE_AUDIT_29 §8.7.
    @ScaledMetric private var spacing6: CGFloat = 6
    @Binding var traits: CharacterTraits

    public var body: some View {
        VStack(alignment: .leading, spacing: spacing6) {
#if os(tvOS)
            LabeledContent {
                TextField(value: $traits.level, format: .number) {
                    Text("Level", bundle: .module)
                }
            } label: {
                Text("Level", bundle: .module)
            }
#else
            Stepper(value: $traits.level, in: CharacterTraits.levelRange) {
                Text("Level \(traits.level)", bundle: .module)
            }
#endif
            ItemHeaderEditorBodyHeight(bodyHeight: $traits.bodyHeight)
            Picker(selection: $traits.vision) {
                ForEach(CharacterVision.allCases) { vision in
                    Text(vision.title).tag(vision)
                }
            } label: {
                Text("Sight", bundle: .module)
            }
        }
    }
}

/// The body height in centimeters or feet and inches, and the size category it belongs to. `bodyHeight` is in centimeters.
private struct ItemHeaderEditorBodyHeight: View {
    @ScaledMetric private var spacing6: CGFloat = 6
    @Binding var bodyHeight: String
    /// Empty until one is chosen: the region's unit.
    @AppStorage("bodyHeightUnit") private var chosenUnit = ""
    /// What the field shows, in the unit.
    @State private var text = ""

    private var unit: BodyHeightUnit {
        BodyHeightUnit(rawValue: chosenUnit) ?? BodyHeightUnit(locale: .current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing6) {
            LabeledContent {
                HStack {
                    TextField(text: $text, prompt: Text(verbatim: BodyHeight.text(BodyHeight.standard, unit: unit))) {
                        Text("Body Height", bundle: .module)
                    }
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    Picker(selection: Binding(get: { unit }, set: { chosenUnit = $0.rawValue })) {
                        Text(verbatim: "cm").tag(BodyHeightUnit.metric)
                        Text(verbatim: "ft").tag(BodyHeightUnit.imperial)
                    } label: {
                        Text("Unit", bundle: .module)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            } label: {
                Text("Body Height", bundle: .module)
            }
            Picker(selection: Binding(get: { size }, set: { choose($0) })) {
                ForEach(CreatureSize.allCases) { size in
                    Text(size.title).tag(CreatureSize?.some(size))
                }
            } label: {
                Text("Size", bundle: .module)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("One height or a range. Map figures use it.", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear { showBodyHeight() }
        .onChange(of: unit) { showBodyHeight() }
        .onChange(of: bodyHeight) {
            // A height set elsewhere (a level-up, another device) is shown; what was typed stays as typed.
            if BodyHeight.stored(typed: text, unit: unit) != bodyHeight { showBodyHeight() }
        }
        .onChange(of: text) {
            // Text the field was just given says nothing new: feet and inches would round the centimeters.
            guard text != BodyHeight.text(bodyHeight, unit: unit),
                  let typed = BodyHeight.stored(typed: text, unit: unit) else { return }
            bodyHeight = typed
        }
    }

    private var size: CreatureSize? {
        BodyHeight.centimeters(of: bodyHeight).map { CreatureSize(containing: $0) }
    }

    private func choose(_ size: CreatureSize?) {
        guard let size else { return }
        bodyHeight = BodyHeight.stored(size.centimeters)
        showBodyHeight()
    }

    private func showBodyHeight() {
        text = BodyHeight.text(bodyHeight, unit: unit)
    }
}
