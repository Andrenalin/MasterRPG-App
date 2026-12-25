// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG
import MapRPG
import SwiftUI

// The questions "New Adventure from Generator" asks, and the answers it keeps.

/// What the adventure is about.
enum AdventureGeneratorKind: Int, CaseIterable, Identifiable, Sendable {
    case mystery, dungeonDelve, rescue, monsterHunt, heist, haunting

    var id: Int { rawValue }

    /// The name in a period: there are no dungeons to delve today.
    func title(in period: MapPeriod) -> LocalizedStringResource {
        self == .dungeonDelve && period != .fantasy ? LocalizedStringResource("Facility Raid", bundle: .module) : title
    }

    /// The English words the writing model is told in a period.
    func englishName(in period: MapPeriod) -> String {
        self == .dungeonDelve && period != .fantasy ? "raid on a hidden facility to recover something" : englishName
    }

    var title: LocalizedStringResource {
        switch self {
        case .mystery: LocalizedStringResource("Mystery", bundle: .module)
        case .dungeonDelve: LocalizedStringResource("Dungeon Delve", bundle: .module)
        case .rescue: LocalizedStringResource("Rescue", bundle: .module)
        case .monsterHunt: LocalizedStringResource("Monster Hunt", bundle: .module)
        case .heist: LocalizedStringResource("Heist", bundle: .module)
        case .haunting: LocalizedStringResource("Haunting", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .mystery: "magnifyingglass"
        case .dungeonDelve: "door.left.hand.closed"
        case .rescue: "figure.and.child.holdinghands"
        case .monsterHunt: "pawprint"
        case .heist: "key"
        case .haunting: "moon.stars"
        }
    }

    /// The English words the writing model is told, whatever language the app is in.
    var englishName: String {
        switch self {
        case .mystery: "mystery investigation"
        case .dungeonDelve: "dungeon delve for treasure"
        case .rescue: "rescue of a person who was taken"
        case .monsterHunt: "hunt for a dangerous monster"
        case .heist: "heist to steal a guarded object"
        case .haunting: "haunting that has to be ended"
        }
    }
}

enum AdventureGeneratorTone: Int, CaseIterable, Identifiable, Sendable {
    case heroic, grim, horror, lighthearted

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .heroic: LocalizedStringResource("Heroic", bundle: .module)
        case .grim: LocalizedStringResource("Grim", bundle: .module)
        case .horror: LocalizedStringResource("Horror", bundle: .module)
        case .lighthearted: LocalizedStringResource("Lighthearted", bundle: .module)
        }
    }

    var englishName: String {
        switch self {
        case .heroic: "heroic and adventurous"
        case .grim: "grim and gritty"
        case .horror: "dark and eerie, horror"
        case .lighthearted: "lighthearted and humorous"
        }
    }
}

enum AdventureGeneratorDanger: Int, CaseIterable, Identifiable, Sendable {
    case easy, moderate, dangerous, deadly

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .easy: LocalizedStringResource("Easy", bundle: .module)
        case .moderate: LocalizedStringResource("Moderate", bundle: .module)
        case .dangerous: LocalizedStringResource("Dangerous", bundle: .module)
        case .deadly: LocalizedStringResource("Deadly", bundle: .module)
        }
    }

    var englishName: String {
        switch self {
        case .easy: "easy: few and weak foes"
        case .moderate: "moderate: some foes, one tough"
        case .dangerous: "dangerous: many foes and strong ones"
        case .deadly: "deadly: strong foes in most rooms"
        }
    }
}

/// How big the places are.
enum AdventureGeneratorSize: Int, CaseIterable, Identifiable, Sendable {
    case small, medium, large

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .small: LocalizedStringResource("Small", bundle: .module)
        case .medium: LocalizedStringResource("Medium", bundle: .module)
        case .large: LocalizedStringResource("Large", bundle: .module)
        }
    }

    /// The rooms of one place.
    var roomCount: Int {
        switch self {
        case .small: 6
        case .medium: 9
        case .large: 14
        }
    }
}

/// Where the adventure starts.
enum AdventureGeneratorStart: Int, CaseIterable, Identifiable, Sendable {
    case automatic, tavern, house, shop, temple, manor, fortress
    // Of the present day.
    case bar, apartment, office, policeStation, hospital, warehouse
    // Of the future.
    case cantina, colonyHabitat, spaceStation, starship, researchLab

    var id: Int { rawValue }

    /// Where an adventure of a period can start; the first after "automatic" is the one that is picked when the period is.
    static func choices(in period: MapPeriod) -> [AdventureGeneratorStart] {
        switch period {
        case .fantasy: [.automatic, .tavern, .house, .shop, .temple, .manor, .fortress]
        case .modern: [.automatic, .bar, .apartment, .office, .policeStation, .hospital, .warehouse]
        case .future: [.automatic, .cantina, .colonyHabitat, .spaceStation, .starship, .researchLab]
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .automatic: LocalizedStringResource("Let the Model Choose", bundle: .module)
        case .tavern: LocalizedStringResource("Tavern", bundle: .module)
        case .house: LocalizedStringResource("House", bundle: .module)
        case .shop: LocalizedStringResource("Shop", bundle: .module)
        case .temple: LocalizedStringResource("Temple", bundle: .module)
        case .manor: LocalizedStringResource("Manor", bundle: .module)
        case .fortress: LocalizedStringResource("Fortress", bundle: .module)
        case .bar: LocalizedStringResource("Bar", bundle: .module)
        case .apartment: LocalizedStringResource("Apartment", bundle: .module)
        case .office: LocalizedStringResource("Office", bundle: .module)
        case .policeStation: LocalizedStringResource("Police Station", bundle: .module)
        case .hospital: LocalizedStringResource("Hospital", bundle: .module)
        case .warehouse: LocalizedStringResource("Warehouse", bundle: .module)
        case .cantina: LocalizedStringResource("Cantina", bundle: .module)
        case .colonyHabitat: LocalizedStringResource("Colony Habitat", bundle: .module)
        case .spaceStation: LocalizedStringResource("Space Station", bundle: .module)
        case .starship: LocalizedStringResource("Starship", bundle: .module)
        case .researchLab: LocalizedStringResource("Research Lab", bundle: .module)
        }
    }

    /// The name of the kind of place the map generator knows (`MapPlaces.choices`); empty for "automatic".
    var placeName: String {
        switch self {
        case .automatic: ""
        case .tavern: "tavern with an inn"
        case .house: "house"
        case .shop: "shop"
        case .temple: "temple"
        case .manor: "manor house"
        case .fortress: "fortress"
        case .bar: "city bar"
        case .apartment: "apartment"
        case .office: "office floor"
        case .policeStation: "police station"
        case .hospital: "hospital"
        case .warehouse: "warehouse"
        case .cantina: "spaceport cantina"
        case .colonyHabitat: "colony habitat on another world"
        case .spaceStation: "space station"
        case .starship: "starship"
        case .researchLab: "science fiction research laboratory"
        }
    }
}

/// The answers to the questions of "New Adventure from Generator".
struct AdventureGeneratorSettings: Equatable, Sendable {
    static let locationCountRange = 1...6

    /// When the adventure plays: it decides the places it leads through and what the writer is told.
    var period: MapPeriod = .fantasy {
        didSet {
            let starts = AdventureGeneratorStart.choices(in: period)
            if !starts.contains(start) { start = starts.count > 1 ? starts[1] : .automatic }
        }
    }
    var kind: AdventureGeneratorKind = .mystery
    var tone: AdventureGeneratorTone = .grim
    var danger: AdventureGeneratorDanger = .moderate
    var locationCount = 3
    var size: AdventureGeneratorSize = .medium
    var start: AdventureGeneratorStart = .tavern
    /// What the game master wants the adventure to be about, in their own words. Only the writing model reads it.
    var idea = ""
    var model: AdventureWriterModel = .onDevice
    /// The language the model writes in; the app's language until the game master picks another.
    var language = OutputLanguage.forCurrentLocale()
    /// The Character folders the creatures and people are taken from.
    var folderIds: Set<UUID> = []
    /// The Table folders a Solo Game takes what is hidden at its places from.
    var tableFolderIds: Set<UUID> = []
    var seed: UInt64 = 1
    /// Set for a Co-Master game: the hours and the party decide the places, their size and how many creatures stand in a room.
    var coMaster: CoMasterSettings?
    /// The character Rules new people are made with; `nil` makes them simple Characters like the creatures.
    var creationRuleId: UUID?
    var levelUpRuleId: UUID?
    /// The Character whose entries every new person, monster and animal gets; `nil` for none.
    var templateId: UUID?
    /// The party's level outside a Co-Master game, whose party has its own.
    var partyLevel = 1

    var effectivePartyLevel: Int {
        coMaster?.party.level ?? partyLevel
    }

    /// The places of the adventure: those of the hours of a Co-Master game, otherwise the game master's choice.
    var places: Int {
        coMaster.map { CoMasterPlan.shape(forHours: $0.hours).places } ?? locationCount
    }

    /// How big the places are: set by the hours of a Co-Master game.
    var placeSize: AdventureGeneratorSize {
        coMaster.map { CoMasterPlan.shape(forHours: $0.hours).size } ?? size
    }

    /// The most creatures of one kind in a room; no limit outside a Co-Master game.
    var creatureLimit: Int {
        coMaster.map { CoMasterPlan.creatureLimit(party: $0.party, danger: danger) } ?? .max
    }

    /// The kind of adventure as the writers are told it.
    var typeDescription: String {
        kind.englishName(in: period)
    }

    /// The tone as the writers are told it, with the time the story plays in when it is not the old one.
    var toneDescription: String {
        switch period {
        case .fantasy: tone.englishName
        case .modern: tone.englishName + ", set in the present day without magic"
        case .future: tone.englishName + ", set in the far future, science fiction"
        }
    }

    /// The questions of the outline writer: the places are those the map generator can build.
    func outlineRequest(language: String) -> AdventureOutlineRequest {
        AdventureOutlineRequest(
            type: typeDescription, tone: toneDescription, danger: danger.englishName,
            locationCount: min(max(places, Self.locationCountRange.lowerBound), Self.locationCountRange.upperBound),
            startPlace: start.placeName, places: MapPlaces.choices(in: period),
            idea: idea.trimmingCharacters(in: .whitespacesAndNewlines), language: language, model: model
        )
    }

    /// How worn the place number `index` (from 0) is: the place the party starts in is kept up, a haunting or a delve goes to
    /// abandoned and ruined places, the rest are worn.
    func condition(ofLocation index: Int) -> MapPlaceCondition {
        if index == 0, kind != .haunting { return .intact }
        switch kind {
        case .haunting: return index == 0 ? .worn : .ruined
        case .dungeonDelve: return .abandoned
        default: return .worn
        }
    }
}

#endif
