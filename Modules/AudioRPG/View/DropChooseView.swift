// @copyright André Trettin

import CoreRPG
import SwiftUI

/// A drop area for one Audio, like the photo's: drop an Audio on it or choose one, and remove
/// it with the minus button.
struct DropChooseView: View {
    let selectionModel: ItemSelectionModel

    @Environment(AudioRootModel.self) private var root
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        DropItemModuleArea(module: root.configurable.module, contentView: {
            Group {
                if let model {
                    DropChooseAudioLabel(model: model)
                } else {
                    EmptyDropButton(selectionModel: selectionModel)
                }
            }
            .frame(height: 128)
        }, dropAction: addLink(name:itemId:entryId:))
        .containerShape(.rect(cornerRadius: 24))
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.accentColor.tertiary)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.accentColor.secondary, lineWidth: 2)
        }
        .padding(1)
        .overlay(alignment: .topTrailing) {
            Button(role: .destructive) {
                withAnimation(Animation.default.reduced(if: reduceMotion)) {
                    selectionModel.selection = []
                }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .imageScale(.large)
                    .foregroundStyle(.white, .red, .red)
            }
            .accessibilityLabel(Text("Remove", bundle: .module))
            .frame(minWidth: 44, minHeight: 44)
            .borderLessTVButtonStyle()
            .padding(4)
            .contentShape(.circle)
            .opacity(selectionModel.itemId != nil ? 1.0 : 0.0)
            .allowsHitTesting(selectionModel.itemId != nil)
            .accessibilityHidden(selectionModel.itemId == nil)
            .disabled(selectionModel.itemId == nil)
        }
    }

    private var model: AudioModel? {
        guard let itemId = selectionModel.itemId else { return nil }
        return root.itemController.itemSync(for: itemId)
    }

    private func addLink(name: String, itemId: UUID, entryId: UUID?) {
        selectionModel.selection = [WindowItemSelection(itemId: itemId, entryId: entryId)]
    }
}

/// The chosen Audio in the drop area: its name beside a waveform.
private struct DropChooseAudioLabel: View {
    let model: AudioModel

    var body: some View {
        Label {
            Text(model.name)
                .lineLimit(2)
        } icon: {
            Image(systemName: "waveform")
                .imageScale(.large)
        }
        .font(.headline)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
    }
}

#Preview(traits: .mockData) {
    ManagedNavigationStack {
        DropChooseView(selectionModel: ItemSelectionModel(selection: [WindowItemSelection(itemId: AudioModel.previewId)]))
    }
}
