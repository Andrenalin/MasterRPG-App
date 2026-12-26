// @copyright André Trettin

#if !os(tvOS)
import CoreRPG
import SwiftUI
import TipKit

/// A single, stable glass control for the regular Ask AI presentation.
///
/// Keeping the glass node alive while its contents expand avoids repeatedly
/// destroying and recreating two views with the same glass-effect identity.
/// That lifecycle could leave Liquid Glass continuously rendering after rapid
/// open/close/open interactions.
struct SheetAIAssistantStandardControl: View {
    let generatorController: GeneratorController
    let module: NetworkModules
    @Binding var messageText: String
    let isExpanded: Bool
    // Not `private`: unlike a `@FocusState` the view owns, this is a `.Binding` projection
    // supplied by the parent (functions like a `@Binding` parameter) — see CODE_AUDIT §8.5,
    // and `SheetEntryView.focusedEntryId` for the established codebase pattern.
    @FocusState.Binding var isTextFieldFocused: Bool
    let submitAction: () -> Void
    let toggleAction: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The room inside the glass capsule and its text field; grows with the text size.
    @ScaledMetric private var iconInset: CGFloat = 10
    @ScaledMetric private var insetHorizontal: CGFloat = 12
    @ScaledMetric private var fieldInsetVertical: CGFloat = 6
    @ScaledMetric private var capsuleInsetVertical: CGFloat = 8

    /// Whether the change is exactly one newline appended at the end, which is what pressing
    /// Return on the keyboard produces. Pasted text and edits in the middle do not match.
    static func isReturnKeyPress(from oldValue: String, to newValue: String) -> Bool {
        newValue.count == oldValue.count + 1 && newValue == oldValue + "\n"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Button {
                toggleAction()
            } label: {
                Label {
                    Text(isExpanded ? "Hide Ask AI" : "Ask AI", bundle: .module)
                } icon: {
                    Image(systemName: NetworkModules.generator.icon)
                        .imageScale(.large)
                        .padding(iconInset)
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .popoverTip(MasterRPGTips.askAI)

            if isExpanded {
                TextField(
                    String(localized: "Type your request...", bundle: .module),
                    text: $messageText,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .accessibilityIdentifier("generator.askAI.prompt")
                .focused($isTextFieldFocused)
                .onSubmit(submitAction)
#if os(iOS) || os(visionOS)
                // A vertical-axis field inserts a newline for Return instead of calling
                // `onSubmit`, so a Return typed at the end is turned back into a submit.
                .onChange(of: messageText) { oldValue, newValue in
                    guard Self.isReturnKeyPress(from: oldValue, to: newValue) else { return }
                    messageText = oldValue
                    submitAction()
                }
                .submitLabel(.send)
#endif
                .disabled(!generatorController.availability || generatorController.model.isLoading)
                .padding(.horizontal, insetHorizontal)
                .padding(.vertical, fieldInsetVertical)
                .background(theme.background(for: .value), in: .capsule)
                .overlay {
                    Capsule()
                        .strokeBorder(.secondary.opacity(0.3), lineWidth: 1)
                }
                .overlay(alignment: .trailing) {
                    if generatorController.model.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel(Text("Generating sheet content", bundle: .module))
                            .padding(.trailing)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .foregroundStyle(theme.foregroundColor)
        .padding(.horizontal, isExpanded ? insetHorizontal : 0)
        .padding(.vertical, isExpanded ? capsuleInsetVertical : 0)
        .animation(reduceMotion ? nil : .smooth, value: isExpanded)
#if os(visionOS)
        .background(.regularMaterial, in: .capsule)
#else
        .glassEffectAll(
            .regular.tint(theme.tint(for: module)).interactive(),
            in: .capsule
        )
#endif
    }
}

#Preview("Sheet AI Composer") {
    @Previewable @Namespace var namespace
    @Previewable @State var message = "Create a dramatic encounter"
    @Previewable @State var isExpanded: Bool = false
    @Previewable @FocusState var isFocused: Bool
    
    VStack {
        SheetAIAssistantStandardControl(generatorController: GeneratorController(), module: .adventure, messageText: $message, isExpanded: true, isTextFieldFocused: $isFocused, submitAction: {}, toggleAction: {})
    }
}
#endif
