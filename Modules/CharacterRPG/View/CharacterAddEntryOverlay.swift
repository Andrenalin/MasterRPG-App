// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Overlay control for adding a plain-text entry to a character sheet during play.
///
/// Mirrors the position and interaction of `sheetAIAssistant` (Ask AI) used by other
/// modules' game views, but performs no AI generation: the typed text is split into
/// a name/content pair and saved as a new `ValueEntryModel` through
/// `EntryDataEditable.add(entry:itemId:forceSave:)`. It reconciles the live game
/// view's `SheetRootModel` itself afterward — per `Docu/SHEETS.md`, a `SheetModel`
/// tree never re-derives from domain changes on its own — see `addForcingPersistence(entry:)`.
extension View {
    func characterAddEntryOverlay(root: CharacterRootModel, itemId: UUID) -> some View {
        modifier(CharacterAddEntryInset())
        .overlay(alignment: .bottomTrailing) {
            CharacterAddEntryOverlayContent(root: root, itemId: itemId)
                .padding(.horizontal)
                .padding(.bottom)
        }
    }
}

/// The room left below the list for the add-entry button. Scaled: a fixed 80 pt was too
/// little for the button at large text sizes, which then covered the last entries.
/// See CODE_AUDIT_30 §8.6.
private struct CharacterAddEntryInset: ViewModifier {
    @ScaledMetric private var reservedHeight: CGFloat = 80

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, alignment: .center, spacing: 12) {
            Color.clear
                .frame(height: reservedHeight)
                .allowsHitTesting(false)
        }
    }
}

/// Keeps the glass node alive while its contents expand, matching
/// `SheetAIAssistantContent`'s rationale for the Ask AI control.
struct CharacterAddEntryOverlayContent: View {
    let root: CharacterRootModel
    let itemId: UUID

    var body: some View {
        GlassEffectContainerAll {
            CharacterAddEntryControl(root: root, itemId: itemId)
        }
    }
}

struct CharacterAddEntryControl: View {
    let root: CharacterRootModel
    let itemId: UUID

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isTextFieldFocused: Bool

    @State private var isExpanded = false
    @State private var text = ""

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Button {
                toggle()
            } label: {
                Label {
                    Text(isExpanded ? "Hide Add Entry" : "Add Entry", bundle: .module)
                } icon: {
                    Image(systemName: "plus")
                        .imageScale(.large)
                        .padding(10)
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.primary)

            if isExpanded {
                TextField(
                    String(localized: "Name: content", bundle: .module),
                    text: $text
                )
                .textFieldStyle(.plain)
                .focused($isTextFieldFocused)
                .onSubmit(submit)
                .onKeyPress(.return) {
                    submit()
                    return .handled
                }
#if os(iOS)
                .submitLabel(.send)
#endif
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(theme.background(for: .value), in: .capsule)
                .overlay {
                    fieldBorderShape
                        .strokeBorder(.secondary.opacity(0.3), lineWidth: 1)
                }
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .foregroundStyle(theme.foregroundColor)
        .padding(.horizontal, isExpanded ? 12 : 0)
        .padding(.vertical, isExpanded ? 8 : 0)
        .animation(reduceMotion ? nil : .smooth, value: isExpanded)
#if os(visionOS)
        .background(.regularMaterial, in: .capsule)
#else
        .glassEffectAll(
            .regular.tint(theme.tint(for: .value)).interactive(),
            in: .capsule
        )
#endif
    }

    private var fieldBorderShape: some InsettableShape {
        .capsule
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .smooth) {
            isExpanded.toggle()
        }
        if isExpanded {
            Task {
                await Task.yield()
                isTextFieldFocused = true
            }
        } else {
            isTextFieldFocused = false
        }
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let parts = trimmed.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let name = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let content = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""

        let entry = root.editController.create(name: name, content: content)
        addForcingPersistence(entry: entry)

        text = ""
        isTextFieldFocused = false
        withAnimation(reduceMotion ? nil : .smooth) {
            isExpanded = false
        }
    }

    /// Entries added here are meant to outlive the session, so they persist with
    /// `forceSave: true`, like the inline editor's value changes. The edit goes through
    /// the controller, not a model the view mutates. See CODE_AUDIT_Edit_Save §8.4.
    private func addForcingPersistence(entry: ValueEntryModel) {
        root.editController.add(entry: entry, itemId: itemId, forceSave: true)
        // Reconcile the live game view's own SheetRootModel; the controller does not.
        root.editController.editorModel.gameSheetRootModel?.updateFromRoot()
    }
}

#Preview("Character Add Entry") {
    @Previewable @Environment(\.appTheme) var theme
    let backgroundShape: some Shape = .rect
    backgroundShape.fill(theme.backgroundGradient)
        .overlay {
            CharacterAddEntryOverlayContent(root: .preview, itemId: UUID())
                .padding()
        }
}
