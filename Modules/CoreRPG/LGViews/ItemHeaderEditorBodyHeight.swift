// @copyright André Trettin

import SwiftUI

/// The body height as one height or a range, in centimeters or feet and inches, and the size category it belongs to.
/// `bodyHeight` is in centimeters.
struct ItemHeaderEditorBodyHeight: View {
    init(bodyHeight: Binding<String>) {
        _bodyHeight = bodyHeight
        _draft = State(initialValue: BodyHeightDraft(value: bodyHeight.wrappedValue))
    }

    @ScaledMetric private var spacing6: CGFloat = 6
    @Binding private var bodyHeight: String
    /// Empty until one is chosen: the region's unit.
    @AppStorage("bodyHeightUnit") private var chosenUnit = ""
    @State private var draft: BodyHeightDraft

    private var unit: BodyHeightUnit {
        BodyHeightUnit(rawValue: chosenUnit) ?? BodyHeightUnit(locale: .current)
    }

    private var unitSelection: Binding<BodyHeightUnit> {
        Binding(get: { unit }, set: { chosenUnit = $0.rawValue })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing6) {
#if os(macOS)
            // The label "Body Height" stands next to all of this.
            HStack {
                ItemHeaderEditorHeightModePicker(mode: $draft.mode)
                    .fixedSize()
                ItemHeaderEditorUnitPicker(unit: unitSelection)
            }
            switch draft.mode {
            case .fixed:
                ItemHeaderEditorHeightFields(title: Text("Height", bundle: .module), centimeters: $draft.fixed, unit: unit)
            case .range:
                HStack {
                    ItemHeaderEditorHeightFields(title: Text("From", bundle: .module), centimeters: $draft.lower, unit: unit)
                    Text(verbatim: "–")
                        .accessibilityHidden(true)
                    ItemHeaderEditorHeightFields(title: Text("To", bundle: .module), centimeters: $draft.upper, unit: unit)
                }
            }
            ItemHeaderEditorSizePicker(draft: $draft)
                .fixedSize()
#else
            LabeledContent {
                HStack {
                    ItemHeaderEditorHeightModePicker(mode: $draft.mode)
                        .fixedSize()
                    ItemHeaderEditorUnitPicker(unit: unitSelection)
                }
            } label: {
                Text("Body Height", bundle: .module)
            }
            switch draft.mode {
            case .fixed:
                ItemHeaderEditorHeightRow(title: Text("Height", bundle: .module), centimeters: $draft.fixed, unit: unit)
            case .range:
                ItemHeaderEditorRangeRow(lower: $draft.lower, upper: $draft.upper, unit: unit)
            }
            ItemHeaderEditorSizePicker(draft: $draft)
#endif
            ItemHeaderEditorHeightHint(draft: draft)
        }
        .onChange(of: bodyHeight) {
            // A height set elsewhere (a level-up, another device) is shown; what was typed stays as typed.
            if draft.value != bodyHeight { draft = BodyHeightDraft(value: bodyHeight) }
        }
        .onChange(of: draft) {
            // The same height written another way ("1,75 m") is not a change.
            guard let value = draft.value,
                  BodyHeight.centimeters(of: value) != BodyHeight.centimeters(of: bodyHeight) else { return }
            bodyHeight = value
        }
    }
}

/// What the map figures make of the height, or that the fields make none yet.
private struct ItemHeaderEditorHeightHint: View {
    let draft: BodyHeightDraft

    var body: some View {
        Group {
            if draft.value == nil {
                Text("Enter a height to save it.", bundle: .module)
                    .foregroundStyle(.red)
            } else if draft.mode == .range {
                Text("Each map figure gets a height from this range.", bundle: .module)
                    .foregroundStyle(.secondary)
            } else {
                Text("Map figures use it.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }
}

private struct ItemHeaderEditorUnitPicker: View {
    @Binding var unit: BodyHeightUnit

    var body: some View {
        Picker(selection: $unit) {
            Text(verbatim: "cm").tag(BodyHeightUnit.metric)
            Text(verbatim: "ft").tag(BodyHeightUnit.imperial)
        } label: {
            Text("Unit", bundle: .module)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

private struct ItemHeaderEditorHeightModePicker: View {
    @Binding var mode: BodyHeightDraft.Mode

    var body: some View {
        Picker(selection: $mode) {
            Text("Fixed", bundle: .module).tag(BodyHeightDraft.Mode.fixed)
            Text("Range", bundle: .module).tag(BodyHeightDraft.Mode.range)
        } label: {
            Text("Height Type", bundle: .module)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

private struct ItemHeaderEditorSizePicker: View {
    @Binding var draft: BodyHeightDraft

    var body: some View {
        Picker(selection: Binding(get: { draft.size }, set: { if let size = $0 { draft.choose(size) } })) {
            ForEach(CreatureSize.allCases) { size in
                Text(size.title).tag(CreatureSize?.some(size))
            }
        } label: {
            Text("Size", bundle: .module)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

#if !os(macOS)
/// One height with its label.
private struct ItemHeaderEditorHeightRow: View {
    let title: Text
    @Binding var centimeters: Int?
    let unit: BodyHeightUnit

    var body: some View {
        LabeledContent {
            ItemHeaderEditorHeightFields(title: title, centimeters: $centimeters, unit: unit)
        } label: {
            title
        }
    }
}

/// Both ends of a range in one line, or in two where they do not fit (large text).
private struct ItemHeaderEditorRangeRow: View {
    @Binding var lower: Int?
    @Binding var upper: Int?
    let unit: BodyHeightUnit

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text("From", bundle: .module)
                ItemHeaderEditorHeightFields(title: Text("From", bundle: .module), centimeters: $lower, unit: unit)
                Spacer()
                Text("To", bundle: .module)
                ItemHeaderEditorHeightFields(title: Text("To", bundle: .module), centimeters: $upper, unit: unit)
            }
            VStack {
                ItemHeaderEditorHeightRow(title: Text("From", bundle: .module), centimeters: $lower, unit: unit)
                ItemHeaderEditorHeightRow(title: Text("To", bundle: .module), centimeters: $upper, unit: unit)
            }
        }
    }
}
#endif

/// One height, typed as centimeters or as feet and inches.
private struct ItemHeaderEditorHeightFields: View {
    let title: Text
    @Binding var centimeters: Int?
    let unit: BodyHeightUnit

    /// What the fields show. `main` is the centimeters or the feet.
    @State private var main = ""
    @State private var inches = ""

    var body: some View {
        HStack {
            switch unit {
            case .metric:
                ItemHeaderEditorHeightField(text: $main, label: title)
                Text(verbatim: "cm")
            case .imperial:
                ItemHeaderEditorHeightField(text: $main, label: Text("Feet", bundle: .module), isShort: true)
                Text(verbatim: "ft")
                ItemHeaderEditorHeightField(text: $inches, label: Text("Inches", bundle: .module), isShort: true)
                Text(verbatim: "in")
            }
        }
        // Otherwise the label takes half the row and "ft" and "in" wrap.
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .onAppear { show() }
        .onChange(of: unit) { show() }
        .onChange(of: centimeters) {
            if typed != centimeters { show() }
        }
        .onChange(of: main) { read() }
        .onChange(of: inches) { read() }
    }

    private var typed: Int? {
        switch unit {
        case .metric: Int(main)
        case .imperial: BodyHeight.centimeters(feet: Int(main), inches: Int(inches))
        }
    }

    private var shown: (main: String, inches: String) {
        guard let centimeters else { return ("", "") }
        switch unit {
        case .metric:
            return ("\(centimeters)", "")
        case .imperial:
            let value = BodyHeight.feetAndInches(centimeters)
            return ("\(value.feet)", "\(value.inches)")
        }
    }

    private func show() {
        (main, inches) = shown
    }

    private func read() {
        // Text the fields were just given says nothing new: feet and inches would round the centimeters.
        guard main != shown.main || (unit == .imperial && inches != shown.inches) else { return }
        centimeters = typed
    }
}

/// A short field for digits.
private struct ItemHeaderEditorHeightField: View {
    @Binding var text: String
    let label: Text
    /// For feet and inches, which have two digits: four of these fields stand in one line.
    var isShort = false

#if os(macOS)
    @ScaledMetric private var width: CGFloat = 48
    @ScaledMetric private var shortWidth: CGFloat = 48
#else
    @ScaledMetric private var width: CGFloat = 72
    @ScaledMetric private var shortWidth: CGFloat = 44
#endif

    var body: some View {
        TextField(text: $text) { label }
            .labelsHidden()
#if !os(tvOS)
            .textFieldStyle(.roundedBorder)
#endif
            .multilineTextAlignment(.trailing)
            .autocorrectionDisabled()
#if !os(macOS)
            // The number pad has no key that closes it; this keyboard has return.
            .keyboardType(.numbersAndPunctuation)
#endif
            .submitLabel(.done)
            .frame(width: isShort ? shortWidth : width)
            .onChange(of: text) {
                let digits = String(text.filter { $0.isASCII && $0.isNumber }.prefix(5))
                if digits != text { text = digits }
            }
    }
}
