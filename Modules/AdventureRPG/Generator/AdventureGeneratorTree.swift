// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG

/// The decision tree of a Co-Master story: how the places of the outline are laid out into steps, and the entries of the
/// Adventure that spell the steps out (see `CoMasterTree` for how an entry says what a step is). Pure, so the shape and the
/// links can be tested.
enum AdventureGeneratorTree {
    /// The places in the order of the outline, grouped into layers: the party visits one place of every layer. Four places or
    /// more give the second layer two places to choose between, so two runs of the story can visit different places.
    static func layers(placeCount: Int) -> [[Int]] {
        guard placeCount > 0 else { return [] }
        guard placeCount >= 4 else { return (0..<placeCount).map { [$0] } }
        return [[0], [1, 2]] + (3..<placeCount).map { [$0] }
    }

    /// Plain words for what the choice writer did not give, and the fixed words of the tree.
    struct Words: Equatable {
        var texts: AdventureChoiceTexts

        func choice(_ index: Int, firstPlace: String) -> String {
            texts.choices[index] ?? [
                String(localized: "Explore \(firstPlace)", bundle: .module),
                String(localized: "Look around first", bundle: .module),
                String(localized: "Give up and leave", bundle: .module)
            ][index]
        }

        func answer(_ index: Int, firstPlace: String) -> String {
            texts.answers[index] ?? [
                String(localized: "Go to \(firstPlace)", bundle: .module),
                String(localized: "Give up and leave", bundle: .module)
            ][index]
        }

        var scene: String {
            texts.scene ?? String(localized: "You take a moment to look around. Nothing stands in your way, but the longer you wait, the colder the trail gets.", bundle: .module)
        }

        var walkAway: String {
            texts.walkAway ?? String(localized: "You turn your back on the story. Whatever is going on here goes on without you, and you never learn the truth.", bundle: .module)
        }

        var flee: String {
            texts.flee ?? String(localized: "You run, and the danger stays behind you. What you left unfinished stays unfinished.", bundle: .module)
        }
    }

    /// The entries of the Adventure: the start, the scene of looking around, one step for every place, and the three endings
    /// (the quest is done, the party gave up, the party fled). The first entry is the start.
    static func entries(
        adventureId: UUID, outline: AdventureOutline, locations: [AdventureGeneratedLocation], lootTable: AdventureGeneratorAssembler.LootTable?,
        words: Words
    ) -> [AdventureEntryModel] {
        guard let firstLocation = locations.first else { return [] }
        let startId = UUID(), lookId = UUID(), victoryId = UUID(), walkAwayId = UUID(), fleeId = UUID()
        let placeIds = locations.map { _ in UUID() }

        func go(_ label: String, to id: UUID) -> String {
            "\(CoMasterTree.goMarker) " + LinkBuilder.markdown(name: label, module: .adventure, itemId: adventureId, entryId: id)
        }
        func retreat(_ label: String, to id: UUID) -> String {
            "\(CoMasterTree.retreatMarker) " + LinkBuilder.markdown(name: label, module: .adventure, itemId: adventureId, entryId: id)
        }
        func entry(_ id: UUID, _ name: String, _ parts: [String]) -> AdventureEntryModel {
            AdventureEntryModel(id: id, name: name, content: parts.filter { !$0.isEmpty }.joined(separator: "\n\n"), adventureId: adventureId)
        }

        let layers = layers(placeCount: locations.count)
        let firstName = firstLocation.location.name
        var entries: [AdventureEntryModel] = []

        entries.append(entry(startId, outline.title, [
            outline.hook,
            [
                go(words.choice(0, firstPlace: firstName), to: placeIds[0]),
                go(words.choice(1, firstPlace: firstName), to: lookId),
                go(words.choice(2, firstPlace: firstName), to: walkAwayId)
            ].joined(separator: "\n")
        ]))
        entries.append(entry(lookId, String(localized: "Looking around", bundle: .module), [
            words.scene,
            [go(words.answer(0, firstPlace: firstName), to: placeIds[0]), go(words.answer(1, firstPlace: firstName), to: walkAwayId)].joined(separator: "\n")
        ]))

        for (layerIndex, layer) in layers.enumerated() {
            let next = layerIndex + 1 < layers.count ? layers[layerIndex + 1] : []
            for index in layer {
                let generated = locations[index]
                let maps = generated.saved.mapIds.map { id in
                    LinkBuilder.markdown(name: generated.saved.mapNames[id] ?? generated.location.name, module: .map, itemId: id)
                }
                var choices: [String] = []
                if next.isEmpty {
                    choices.append(go(String(localized: "Finish the adventure", bundle: .module), to: victoryId))
                } else if next.count == 1 {
                    choices.append(go(String(localized: "Go on to \(locations[next[0]].location.name)", bundle: .module), to: placeIds[next[0]]))
                } else {
                    for target in next {
                        choices.append(go(String(localized: "Follow the trail to \(locations[target].location.name)", bundle: .module), to: placeIds[target]))
                    }
                }
                // The last place is the end of the road: no one runs from it.
                if !next.isEmpty { choices.append(retreat(String(localized: "Run away", bundle: .module), to: fleeId)) }
                entries.append(entry(placeIds[index], generated.location.name, [
                    generated.location.summary, maps.joined(separator: "\n"), choices.joined(separator: "\n")
                ]))
                // The rooms of the place stand after it, where the game master reads and edits them.
                entries += generated.roomEntries
            }
        }

        var ending = [outline.ending.isEmpty ? String(localized: "The party has done what it came for. The story ends here.", bundle: .module) : outline.ending]
        if let lootTable {
            let link = LinkBuilder.markdown(name: lootTable.name, module: .table, itemId: lootTable.id)
            ending.append(String(localized: "Loot to roll: \(link)", bundle: .module))
        }
        entries.append(entry(victoryId, String(localized: "Ending", bundle: .module), ending))
        entries.append(entry(walkAwayId, String(localized: "The party walks away", bundle: .module), [words.walkAway]))
        entries.append(entry(fleeId, String(localized: "The party flees", bundle: .module), [words.flee]))
        return entries
    }
}

#endif
