// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Level and body height as typed in the Character view, saved once instead of on every keystroke.
@MainActor @Observable
final class CharacterTraitsDraftModel {
    private(set) var itemId: UUID?
    var traits = CharacterTraits(level: ValueModel.defaultLevel, bodyHeight: "")
    @ObservationIgnored private var stored = CharacterTraits(level: ValueModel.defaultLevel, bodyHeight: "")

    var hasChanges: Bool { traits != stored }

    /// Takes the stored values of another Character, or a change made elsewhere.
    func reset(itemId: UUID, traits: CharacterTraits) {
        // What this model saved itself comes back: nothing to do, and what was typed since stays.
        guard itemId != self.itemId || traits != stored else { return }
        self.itemId = itemId
        self.traits = traits
        stored = traits
    }

    /// Hands the changed values to `save` once.
    func commit(_ save: (UUID, CharacterTraits) -> Void) {
        guard let itemId, hasChanges else { return }
        stored = traits
        save(itemId, traits)
    }
}

/// The level and body height of a Character, to be seen and changed right in its view, with "Level Up…".
struct CharacterTraitsSection: View {
    let root: CharacterRootModel
    let model: ValueModel

    @State private var draft = CharacterTraitsDraftModel()
#if !os(tvOS)
    @State private var levelUp: CharacterLevelUpModel?
#endif

    var body: some View {
        @Bindable var draft = draft
        Section {
            ItemHeaderEditorTraitsSection(traits: $draft.traits)
                .onSubmit(commit)
#if !os(tvOS)
            if root.ruleProvider != nil {
                Button {
                    commit()
                    levelUp = levelUp ?? root.levelUpSteps.map { CharacterLevelUpModel(steps: $0) }
                    levelUp?.begin(characterId: model.id)
                } label: {
                    Label {
                        Text("Level Up…", bundle: .module)
                    } icon: {
                        Image(systemName: "arrow.up.circle")
                    }
                }
            }
#endif
        }
        .onChange(of: model.id, initial: true) { oldId, _ in
            if oldId != model.id { commit() }
            draft.reset(itemId: model.id, traits: model.traits)
        }
        .onChange(of: model.traits) { _, traits in
            draft.reset(itemId: model.id, traits: traits)
        }
        // The level is a tap and saved at once; a height is typed, and saved when the typing pauses.
        .onChange(of: draft.traits.level) { commit() }
        .task(id: draft.traits.bodyHeight) {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            commit()
        }
        .onDisappear(perform: commit)
#if !os(tvOS)
        .sizedSheet(
            isPresented: Binding(get: { levelUp?.isPresented == true }, set: { if !$0 { levelUp?.close() } }),
            idealSize: .panelSheet
        ) {
            if let levelUp {
                CharacterLevelUpView(model: levelUp)
            }
        }
#endif
    }

    private func commit() {
        let editController = root.editController
        draft.commit { itemId, traits in
            // The editor persists also during a game.
            editController.updateTraits(traits, itemId: itemId, forceSave: true)
            editController.editorModel.sheetRootModel?.updateFromRoot()
        }
    }
}

#Preview(traits: .mockData) {
    CharacterTraitsSection(root: .preview, model: .preview)
}
