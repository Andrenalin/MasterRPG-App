// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Names for a Character made without a model. They are invented and belong to no language.
enum CharacterFantasyNames {
    enum Gender: Hashable, CaseIterable {
        case female, male, unknown

        /// The gender a choice of the Rule names, from the values of a Character.
        init(values: [String: String]) {
            let words = Set(values.values.map { $0.lowercased() })
            if words.contains(where: { ["female", "weiblich", "frau", "woman"].contains($0) }) {
                self = .female
            } else if words.contains(where: { ["male", "männlich", "mann", "man"].contains($0) }) {
                self = .male
            } else {
                self = .unknown
            }
        }
    }

    static let female = [
        "Aelis", "Brenna", "Celwyn", "Dara", "Elin", "Faye", "Gwenna", "Hilde", "Isra", "Jorunn", "Kaia", "Liora", "Mira",
        "Nessa", "Orla", "Petra", "Runa", "Sanne", "Talia", "Una", "Vessa", "Wren", "Ylva", "Zora",
    ]
    static let male = [
        "Alrik", "Bram", "Corvin", "Darin", "Eskil", "Falk", "Gorin", "Hakon", "Ivo", "Joren", "Kuno", "Lorik", "Magnus",
        "Nils", "Oren", "Piet", "Rurik", "Soren", "Torben", "Ulric", "Varo", "Wendel", "Yorick", "Zeno",
    ]
    static let bynames = [
        "Ashford", "Blackwater", "Brightwood", "Coppervein", "Dawnwalker", "Elmshade", "Flintfoot", "Greycloak", "Hollowhill",
        "Ironhand", "Larkspur", "Mossbeard", "Nightbloom", "Oakenshaw", "Quickwater", "Ravenmoor", "Stormcrow", "Thornfield",
        "Underbough", "Whitlock",
    ]

    /// A first name and a byname.
    static func random(_ gender: Gender, using generator: inout some RandomNumberGenerator) -> String {
        let names = switch gender {
        case .female: female
        case .male: male
        case .unknown: female + male
        }
        let first = names.randomElement(using: &generator) ?? names[0]
        let byname = bynames.randomElement(using: &generator) ?? bynames[0]
        return "\(first) \(byname)"
    }
}

#endif
