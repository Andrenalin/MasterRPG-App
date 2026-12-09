// @copyright André Trettin

import CoreRPG
import SwiftUI

#Preview(traits: .mockData) {
    @Previewable @Environment(WeatherRootModel.self) var root
    List {
        WeatherAmbientSoundEditor(model: root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items[0]))
    }
}

/// The weather's ambient sound: an Audio that loops while the weather is animated.
struct WeatherAmbientSoundEditor: View {
    let model: WeatherModel

    var body: some View {
        Section {
            WeatherSoundDropArea(model: model, sound: .ambient)
        } header: {
            WeatherSectionHeader(titleKey: "Ambient Sound", bundle: .module)
        }
    }
}

/// Which of the weather's two sounds a drop area edits.
enum WeatherSoundKind {
    /// Loops while the weather is animated.
    case ambient
    /// Plays once for each lightning strike a tap starts.
    case lightning

    @MainActor func audioId(of model: WeatherModel) -> UUID? {
        switch self {
        case .ambient: model.ambientAudioId
        case .lightning: model.lightningAudioId
        }
    }
}

/// A drop area for one of the weather's sounds, like the photo's.
struct WeatherSoundDropArea: View {
    let model: WeatherModel
    let sound: WeatherSoundKind

    @Environment(WeatherRootModel.self) private var root
    /// This editor's own selection, like the photo's: one shared on the root let two open
    /// editors write each other's sound into their weather. See CODE_AUDIT_30 §5.33.
    @State private var selectionAudio = ItemSelectionModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        root.viewController.audioSelection(root: root, selectionModel: selectionAudio)
            .onChange(of: selectionAudio.selection) {
                withAnimation(Animation.easeInOut.reduced(if: reduceMotion)) { save(selectionAudio.itemId) }
            }
            .onChange(of: sound.audioId(of: model), initial: true) {
                withAnimation(Animation.easeInOut.reduced(if: reduceMotion)) { selectionAudio.resetSelection(itemId: sound.audioId(of: model), entryId: nil) }
            }
    }

    private func save(_ audioId: UUID?) {
        switch sound {
        case .ambient:
            root.editController.add(ambientAudioId: audioId, itemId: model.id, forceSave: true)
        case .lightning:
            root.editController.add(lightningAudioId: audioId, itemId: model.id, forceSave: true)
        }
    }
}
