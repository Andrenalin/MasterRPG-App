// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI

/// Who writes the names and descriptions of the places of a generated map.
enum MapWriterChoice: Int, CaseIterable, Identifiable, Sendable {
    case none, onDevice, privateCloud

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .none: LocalizedStringResource("No AI", bundle: .module)
        case .onDevice: LocalizedStringResource("On Device", bundle: .module)
        case .privateCloud: LocalizedStringResource("Private Cloud Compute", bundle: .module)
        }
    }

    /// The model that writes; `nil` for the generator's own words.
    var model: AdventureWriterModel? {
        switch self {
        case .none: nil
        case .onDevice: .onDevice
        case .privateCloud: .privateCloud
        }
    }

    /// The choices this device has: no AI always, the models when they can be used.
    static var available: [MapWriterChoice] {
        allCases.filter { $0.model?.isAvailable ?? true }
    }

    /// The on-device model when there is one.
    static var preferred: MapWriterChoice {
        available.contains(.onDevice) ? .onDevice : .none
    }
}

/// The questions about the texts: what the place is about, who writes and in which language.
struct MapWriterSectionView: View {
    @Binding var idea: String
    @Binding var writer: MapWriterChoice
    @Binding var language: OutputLanguage

    var body: some View {
        Section {
            Picker(selection: $writer) {
                ForEach(MapWriterChoice.available) { choice in
                    Text(choice.title).tag(choice)
                }
            } label: {
                Text("Writer", bundle: .module)
            }
            OutputLanguagePickerView(selectedLanguage: $language, model: writer.model)
            if writer != .none {
                TextField(text: $idea, axis: .vertical) {
                    Text("Idea", bundle: .module)
                }
            }
        } footer: {
            if writer == .none {
                Text("Names and descriptions come from the generator's own lists.", bundle: .module)
            } else {
                Text("The model names the places, their hosts and what they offer. The idea is only read by the model.", bundle: .module)
            }
        }
    }
}

#endif
