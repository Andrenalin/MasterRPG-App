// @copyright André Trettin

import Foundation

/// The offline texts: what the generator writes when no model does. Short on purpose; the writing model replaces them.
enum MapGeneratorTexts {
    /// The sentence a room is described with: what it is, how the place is kept, sometimes a detail of the place.
    static func description(of kind: MapGeneratorKind, settings: MapGeneratorSettings, random: inout MapGeneratorRandom) -> String {
        var sentences = [String(localized: kind.profile.blurb)]
        let conditionLines: [LocalizedStringResource] = switch settings.condition {
        case .intact:
            []
        case .worn:
            [
                LocalizedStringResource("Everything here has seen heavy use.", bundle: .module),
                LocalizedStringResource("The furnishings are old and often mended.", bundle: .module)
            ]
        case .abandoned:
            [
                LocalizedStringResource("Dust and cobwebs cover everything.", bundle: .module),
                LocalizedStringResource("No one has been here for years.", bundle: .module)
            ]
        case .ruined:
            [
                LocalizedStringResource("Part of the ceiling has fallen in.", bundle: .module),
                LocalizedStringResource("Rubble and broken timber fill the corners.", bundle: .module)
            ]
        }
        if let line = random.pick(conditionLines) { sentences.append(String(localized: line)) }

        if random.chance(0.45) {
            let details: [LocalizedStringResource] = switch settings.structure {
            case .building:
                [
                    LocalizedStringResource("The floorboards creak underfoot.", bundle: .module),
                    LocalizedStringResource("A draught stirs the air.", bundle: .module),
                    LocalizedStringResource("A faint smell of smoke hangs in the room.", bundle: .module)
                ]
            case .dungeon:
                [
                    LocalizedStringResource("The walls are cold, rough stone.", bundle: .module),
                    LocalizedStringResource("Water drips somewhere in the dark.", bundle: .module),
                    LocalizedStringResource("An old torch bracket hangs on the wall.", bundle: .module)
                ]
            case .cave:
                [
                    LocalizedStringResource("Water drips from the ceiling.", bundle: .module),
                    LocalizedStringResource("The air is damp and cold.", bundle: .module),
                    LocalizedStringResource("Something rustles high in the dark.", bundle: .module)
                ]
            }
            if let detail = random.pick(details) { sentences.append(String(localized: detail)) }
        }
        return sentences.joined(separator: " ")
    }

    /// The name of the map: what the place is, and its state when it is not intact.
    static func title(settings: MapGeneratorSettings) -> String {
        let purpose = String(localized: settings.purpose.title)
        guard settings.condition != .intact else { return purpose }
        return "\(purpose) (\(String(localized: settings.condition.title)))"
    }

    static func summary(settings: MapGeneratorSettings, roomCount: Int, floorCount: Int) -> String {
        let purpose = String(localized: settings.purpose.title)
        if floorCount > 1 {
            return String(localized: "\(purpose) with \(roomCount) rooms on \(floorCount) floors.", bundle: .module)
        }
        return String(localized: "\(purpose) with \(roomCount) rooms.", bundle: .module)
    }
}
