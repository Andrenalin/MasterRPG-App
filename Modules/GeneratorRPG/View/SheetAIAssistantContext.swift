// @copyright André Trettin

#if !os(tvOS)
import CoreRPG
import SwiftUI
import FoundationModels

public extension View {
    func sheetAIAssistant(
        generatorRoot: GeneratorRootModel?,
        rootModel: SheetRootModel?,
        module: NetworkModules
    ) -> some View {
        modifier(SheetAIAssistantModifier(generatorRoot: generatorRoot, rootModel: rootModel))
    }
}

/// Places the Ask AI control and keeps room for it at the bottom. While an item or entry editor
/// covers the screen, the control is hidden and the room goes back to the editor.
private struct SheetAIAssistantModifier: ViewModifier {
    let generatorRoot: GeneratorRootModel?
    let rootModel: SheetRootModel?

    @State private var isEditorPresented = false
    /// The height of the control as it is drawn, 0 when there is none: a screen without an assistant keeps no room for it.
    @State private var controlHeight: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, alignment: .center, spacing: reservedHeight > 0 ? nil : 0) {
                Color.clear
                    .frame(height: reservedHeight)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomTrailing) {
                SheetAIAssistantPlacement(
                    generatorRoot: generatorRoot,
                    rootModel: rootModel,
                    isHidden: isEditorPresented,
                    height: $controlHeight
                )
            }
            .onPreferenceChange(EditorOverlayPresentedPreferenceKey.self) { isPresented in
                isEditorPresented = isPresented
            }
    }

    private var reservedHeight: CGFloat {
        isEditorPresented ? 0 : controlHeight
    }
}

/// The Ask AI control of a screen, if the screen's item can use it.
///
/// A view of its own, so the observable reads are tracked by its own `body`.
private struct SheetAIAssistantPlacement: View {
    let generatorRoot: GeneratorRootModel?
    let rootModel: SheetRootModel?
    let isHidden: Bool
    @Binding var height: CGFloat
    /// The item's controller, asked for once per item when the view appears instead of in every
    /// pass of `body` (which created, reordered and evicted controllers while rendering).
    /// See CODE_AUDIT_29 §8.6.
    @State private var generatorController: GeneratorController?

    private struct ControllerKey: Hashable {
        let itemId: UUID?
        let hasRoot: Bool
        let isModelAvailable: Bool
    }

    var body: some View {
        Group {
            if let rootModel, let generatorController, generatorController.availability {
                SheetAIAssistantContent(generatorController: generatorController, rootModel: rootModel)
                    .padding(.horizontal)
                    .padding(.bottom)
                    // Hidden rather than removed while an item or entry editor covers the screen:
                    // removing it would end the AI session and recreate the glass node.
                    .opacity(isHidden ? 0 : 1)
                    .allowsHitTesting(!isHidden)
                    .accessibilityHidden(isHidden)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
                    .onDisappear { height = 0 }
            }
        }
        // Also re-asked when the generator root arrives after the view appeared, and when the
        // model becomes available (`SystemLanguageModel` is observable; read here, the body
        // follows it). It was asked once, so Ask AI never appeared after the model finished
        // downloading. See CODE_AUDIT_31 §5.50.
        .task(id: ControllerKey(
            itemId: rootModel?.sheetModel.source.itemId,
            hasRoot: generatorRoot != nil,
            isModelAvailable: GeneratorRootModel.isAssistantModelAvailable
        )) {
            guard let itemId = rootModel?.sheetModel.source.itemId,
                  GeneratorRootModel.isAssistantModelAvailable else {
                generatorController = nil
                return
            }
            generatorController = generatorRoot?.generatorController(forItem: itemId)
        }
    }
}

/// The one assistant presentation attached to a parent detail or game screen.
///
/// iPhone publishes one control to the native tab accessory; larger platforms
/// render one control at the parent screen's bottom edge.
struct SheetAIAssistantContent: View {
    let generatorController: GeneratorController
    let rootModel: SheetRootModel

    var body: some View {
        GlassEffectContainerAll {
            SheetAIAssistantOverlayView(
                generatorController: generatorController,
                rootModel: rootModel
            )
        }
    }
}
#endif
