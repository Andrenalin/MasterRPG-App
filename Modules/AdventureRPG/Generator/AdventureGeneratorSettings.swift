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

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .automatic: LocalizedStringResource("Let the Model Choose", bundle: .module)
        case .tavern: LocalizedStringResource("Tavern", bundle: .module)
        case .house: LocalizedStringResource("House", bundle: .module)
        case .shop: LocalizedStringResource("Shop", bundle: .module)
        case .temple: LocalizedStringResource("Temple", bundle: .module)
        case .manor: LocalizedStringResource("Manor", bundle: .module)
        case .fortress: LocalizedStringResource("Fortress", bundle: .module)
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
        }
    }
}

/// The answers to the questions of "New Adventure from Generator".
struct AdventureGeneratorSettings: Equatable, Sendable {
    static let locationCountRange = 1...6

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
    var seed: UInt64 = 1
    /// Set for a Co-Master game: the hours and the party decide the places, their size and how many creatures stand in a room.
    var coMaster: CoMasterSettings?
    /// The character Rules new people are made with; `nil` makes them simple Characters like the creatures.
    var creationRuleId: UUID?
    var levelUpRuleId: UUID?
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

    /// The questions of the outline writer: the places are those the map generator can build.
    func outlineRequest(language: String) -> AdventureOutlineRequest {
        AdventureOutlineRequest(
            type: kind.englishName, tone: tone.englishName, danger: danger.englishName,
            locationCount: min(max(places, Self.locationCountRange.lowerBound), Self.locationCountRange.upperBound),
            startPlace: start.placeName, places: MapPlaces.choices,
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
