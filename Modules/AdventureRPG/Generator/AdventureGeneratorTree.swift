// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG

/// The village a place of a Solo Game belongs to: where it lies on the region, and its rooms the story plays in.
struct AdventureStoryVillage: Equatable, Sendable {
    var name: String
    var regionMapId: UUID
    var regionRoomId: UUID
    var mapId: UUID
    var innRoomId: UUID
    var innName: String
    var placeRoomId: UUID
}

/// What the story of one place has besides the place itself. What is missing is told in the generator's plain words.
struct AdventureStoryPlace: Equatable, Sendable {
    var village: AdventureStoryVillage?
    var scenes = AdventureScenes()
    /// The conversations in the village: the first with whoever keeps the inn, the second with someone else.
    var talks: [AdventureTalk] = []
    /// What is hidden at the place.
    var lootTable: AdventureGeneratorAssembler.LootTable?
}

/// What the checks of a story are made of. The players roll them at the table; the app never does.
enum AdventureStorySkill: CaseIterable, Sendable {
    case perception, pickLock, persuade, climb, stealth, strength, survival

    func name(code: String) -> String {
        switch self {
        case .perception: AdventureGeneratorLanguage.text("Perception", code: code)
        case .pickLock: AdventureGeneratorLanguage.text("Pick Lock", code: code)
        case .persuade: AdventureGeneratorLanguage.text("Persuade", code: code)
        case .climb: AdventureGeneratorLanguage.text("Climb", code: code)
        case .stealth: AdventureGeneratorLanguage.text("Stealth", code: code)
        case .strength: AdventureGeneratorLanguage.text("Strength", code: code)
        case .survival: AdventureGeneratorLanguage.text("Survival", code: code)
        }
    }

    /// What the players are asked to roll ("Pick Lock: hard").
    func roll(_ difficulty: AdventureStoryDifficulty, code: String) -> String {
        "\(name(code: code)): \(difficulty.name(code: code))"
    }
}

enum AdventureStoryDifficulty: Int, CaseIterable, Sendable {
    case easy, normal, hard, veryHard, extreme

    func name(code: String) -> String {
        switch self {
        case .easy: AdventureGeneratorLanguage.text("easy", code: code)
        case .normal: AdventureGeneratorLanguage.text("normal", code: code)
        case .hard: AdventureGeneratorLanguage.text("hard", code: code)
        case .veryHard: AdventureGeneratorLanguage.text("very hard", code: code)
        case .extreme: AdventureGeneratorLanguage.text("extreme", code: code)
        }
    }

    /// The difficulty of a check: the danger of the story decides between two of them, `turn` which, and `harder` goes past them.
    static func of(_ danger: AdventureGeneratorDanger, turn: Int, harder: Int = 0) -> AdventureStoryDifficulty {
        let pair: [AdventureStoryDifficulty] = switch danger {
        case .easy: [.easy, .normal]
        case .moderate: [.normal, .hard]
        case .dangerous: [.hard, .veryHard]
        case .deadly: [.veryHard, .extreme]
        }
        let picked = pair[turn % pair.count].rawValue + harder
        return AdventureStoryDifficulty(rawValue: min(picked, extreme.rawValue)) ?? .extreme
    }
}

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
        /// The language of the story ("de").
        var code = "en"

        func choice(_ index: Int, firstPlace: String) -> String {
            texts.choices[index] ?? [
                AdventureGeneratorLanguage.text("Set out for \(firstPlace)", code: code),
                AdventureGeneratorLanguage.text("Look around first", code: code),
                AdventureGeneratorLanguage.text("Give up and leave", code: code)
            ][index]
        }

        func answer(_ index: Int, firstPlace: String) -> String {
            texts.answers[index] ?? [
                AdventureGeneratorLanguage.text("Set out for \(firstPlace)", code: code),
                AdventureGeneratorLanguage.text("Give up and leave", code: code)
            ][index]
        }

        var scene: String {
            texts.scene ?? AdventureGeneratorLanguage.text("You take a moment to look around. Nothing stands in your way, but the longer you wait, the colder the trail gets.", code: code)
        }

        var walkAway: String {
            texts.walkAway ?? AdventureGeneratorLanguage.text("You turn your back on the story. Whatever is going on here goes on without you, and you never learn the truth.", code: code)
        }

        var flee: String {
            texts.flee ?? AdventureGeneratorLanguage.text("You run, and the danger stays behind you. What you left unfinished stays unfinished.", code: code)
        }
    }

    /// How the story is told: how much there is of it, how dangerous it is, and which difficulties its checks start with.
    struct Telling: Equatable {
        var amount = CoMasterStoryAmount.medium
        var danger = AdventureGeneratorDanger.moderate
        var seed: UInt64 = 1
    }

    /// The entries of the Adventure: the start and the scene of looking around, then for every place the road to its village,
    /// the village with its conversations, the way into the place, the place and what is found afterwards, and the endings
    /// (the quest is done, the party gave up, and with more than one place the party fled). The first entry is the start. `story` says what each
    /// place has besides, in the order of `locations`; a place without it is told in plain words.
    static func entries(
        adventureId: UUID, outline: AdventureOutline, locations: [AdventureGeneratedLocation], lootTable: AdventureGeneratorAssembler.LootTable?,
        words: Words, story: [AdventureStoryPlace] = [], telling: Telling = Telling()
    ) -> [AdventureEntryModel] {
        guard let firstLocation = locations.first else { return [] }
        var builder = Builder(adventureId: adventureId, code: words.code, telling: telling)
        let startId = UUID(), lookId = UUID(), victoryId = UUID(), walkAwayId = UUID(), fleeId = UUID()
        let roadIds = locations.map { _ in UUID() }
        let places = locations.indices.map { $0 < story.count ? story[$0] : AdventureStoryPlace() }
        /// Where the party is headed: the village, or the place itself without one.
        let destinations = locations.indices.map { places[$0].village?.name ?? locations[$0].location.name }
        let firstName = firstLocation.location.name

        builder.add(startId, outline.title, [
            outline.hook,
            [
                builder.go(words.choice(0, firstPlace: destinations[0]), to: roadIds[0]),
                builder.go(words.choice(1, firstPlace: firstName), to: lookId),
                builder.go(words.choice(2, firstPlace: firstName), to: walkAwayId)
            ].joined(separator: "\n")
        ])
        builder.add(lookId, builder.text("Looking around"), [
            words.scene,
            [
                builder.go(words.answer(0, firstPlace: destinations[0]), to: roadIds[0]),
                builder.go(words.answer(1, firstPlace: firstName), to: walkAwayId)
            ].joined(separator: "\n")
        ])

        let layers = layers(placeCount: locations.count)
        for (layerIndex, layer) in layers.enumerated() {
            let next = layerIndex + 1 < layers.count ? layers[layerIndex + 1] : []
            for index in layer {
                // What leads on from this place: to the next village, to one of two, or to the end.
                let onward = next.isEmpty
                    ? [builder.go(builder.text("Finish the adventure"), to: victoryId)]
                    : next.map { builder.go(builder.text("Travel to \(destinations[$0])"), to: roadIds[$0]) }
                builder.addPlace(
                    locations[index], story: places[index], roadId: roadIds[index], onward: onward,
                    // The last place is the end of the road: no one runs from it.
                    fleeId: next.isEmpty ? nil : fleeId
                )
            }
        }

        var ending = [outline.ending.isEmpty ? builder.text("The party has done what it came for. The story ends here.") : outline.ending]
        if let lootTable { ending.append(builder.loot(lootTable)) }
        builder.add(victoryId, builder.text("Ending"), ending)
        builder.add(walkAwayId, builder.text("The party walks away"), [words.walkAway])
        // With one place there is no way out of a fight: nothing would lead to this ending.
        if locations.count > 1 { builder.add(fleeId, builder.text("The party flees"), [words.flee]) }
        return builder.entries
    }

    /// Writes the entries, step by step.
    private struct Builder {
        let adventureId: UUID
        let code: String
        let telling: Telling
        var entries: [AdventureEntryModel] = []
        /// Turns the difficulty, so that the checks of a story are not all alike.
        private var turn: Int

        init(adventureId: UUID, code: String, telling: Telling) {
            self.adventureId = adventureId
            self.code = code
            self.telling = telling
            turn = Int(telling.seed % 2)
        }

        func text(_ value: String.LocalizationValue) -> String {
            AdventureGeneratorLanguage.text(value, code: code)
        }

        mutating func add(_ id: UUID, _ name: String, _ parts: [String]) {
            entries.append(AdventureEntryModel(id: id, name: name, content: parts.filter { !$0.isEmpty }.joined(separator: "\n\n")))
        }

        private func link(_ marker: String, _ label: String, to id: UUID) -> String {
            // A label is the name of a link: brackets would end it.
            let name = label.replacing("[", with: "(").replacing("]", with: ")").replacing("\n", with: " ")
            return "\(marker) " + LinkBuilder.markdown(name: name, module: .adventure, itemId: adventureId, entryId: id)
        }

        func go(_ label: String, to id: UUID) -> String { link(CoMasterTree.goMarker, label, to: id) }
        private func question(_ label: String, to id: UUID) -> String { link(CoMasterTree.questionMarker, label, to: id) }

        private func map(_ name: String, _ mapId: UUID, room: UUID? = nil) -> String {
            LinkBuilder.markdown(name: name, module: .map, itemId: mapId, entryId: room)
        }

        func loot(_ table: AdventureGeneratorAssembler.LootTable) -> String {
            let link = LinkBuilder.markdown(name: table.name, module: .table, itemId: table.id)
            return text("Loot to roll: \(link)")
        }

        /// A check and where it leads: the players roll, the host says how it went. A step with a check has no other choice.
        private mutating func check(_ skill: AdventureStorySkill, success: UUID, failure: UUID, harder: Int = 0) -> String {
            let difficulty = AdventureStoryDifficulty.of(telling.danger, turn: turn, harder: harder)
            turn += 1
            return [
                "\(CoMasterTree.checkMarker) \(skill.roll(difficulty, code: code))",
                link(CoMasterTree.successMarker, text("It works"), to: success),
                link(CoMasterTree.failureMarker, text("It fails"), to: failure)
            ].joined(separator: "\n")
        }

        mutating func addPlace(
            _ generated: AdventureGeneratedLocation, story: AdventureStoryPlace, roadId: UUID, onward: [String], fleeId: UUID?
        ) {
            let place = generated.location.name
            let villageId = UUID(), approachId = UUID(), placeId = UUID(), afterId = UUID()
            addRoad(roadId, to: villageId, place: place, story: story)
            addVillage(villageId, to: approachId, location: generated.location, story: story)
            addApproach(approachId, to: placeId, place: place, story: story)

            let maps = generated.saved.mapIds.map { map(generated.saved.mapNames[$0] ?? place, $0) }
            var choices = [go(text("Go on"), to: afterId)]
            if let fleeId { choices.append(link(CoMasterTree.retreatMarker, text("Run away"), to: fleeId)) }
            add(placeId, place, [generated.location.summary, maps.joined(separator: "\n"), choices.joined(separator: "\n")])
            // The rooms of the place stand after it, where the game master reads and edits them.
            entries += generated.roomEntries

            addAftermath(afterId, place: place, story: story, onward: onward)
        }

        /// The way to the village: from a medium story on something happens there, and in a huge one something lies beside it.
        private mutating func addRoad(_ id: UUID, to villageId: UUID, place: String, story: AdventureStoryPlace) {
            let village = story.village?.name ?? place
            let regionLink = story.village.map { map($0.name, $0.regionMapId, room: $0.regionRoomId) } ?? ""
            let arrive = go(text("Arrive in \(village)"), to: villageId)
            guard telling.amount != .less else {
                add(id, text("Road to \(village)"), [text("You set out for \(village)."), regionLink, arrive])
                return
            }
            let succeededId = UUID(), failedId = UUID(), detourId = UUID()
            let detourName = story.scenes.detourName ?? text("An abandoned camp")
            let road = story.scenes.road ?? text("The road to \(village) is long, and someone has been here not long before you.")
            // A side step is a choice of its own, before the roll: the roll stands alone.
            var rollId = id
            if telling.amount == .huge {
                rollId = UUID()
                let onward = [question(text("Explore: \(detourName)"), to: detourId), go(text("Press on"), to: rollId)]
                add(id, text("Road to \(village)"), [road, regionLink, onward.joined(separator: "\n")])
            }
            add(rollId, telling.amount == .huge ? text("Road to \(village): the hard part") : text("Road to \(village)"), [
                telling.amount == .huge ? text("The path gets harder to follow.") : road, regionLink,
                check(.survival, success: succeededId, failure: failedId)
            ])
            add(succeededId, text("Road to \(village): it works"), [
                story.scenes.roadSuccess ?? text("You manage it without losing time."), regionLink, arrive
            ])
            add(failedId, text("Road to \(village): it fails"), [
                story.scenes.roadFailure ?? text("It costs you time and some of your strength, but you go on."), tired,
                regionLink, arrive
            ])
            guard telling.amount == .huge else { return }
            add(detourId, detourName, [
                story.scenes.detour ?? text("A cold fire and trampled grass. Whoever rested here left in a hurry, towards \(place)."),
                go(text("Back to the road"), to: id)
            ])
        }

        /// What a roll that failed costs besides what the step tells.
        private var tired: String {
            text("You are tired: until you have rested, your next roll is one step harder.")
        }

        /// The village: the people to talk to, what is worth a look, and the way to the place.
        private mutating func addVillage(_ id: UUID, to approachId: UUID, location: AdventureOutline.Location, story: AdventureStoryPlace) {
            let village = story.village?.name ?? location.name
            let inn = story.village?.innName ?? text("the inn")
            let villageLink = story.village.map { map($0.name, $0.mapId, room: $0.innRoomId) } ?? ""
            var talks = [(id: UUID(), talk: story.talks.first ?? AdventureTalk(), fallback: text("the innkeeper"))]
            if telling.amount == .huge {
                talks.append((UUID(), story.talks.count > 1 ? story.talks[1] : AdventureTalk(), text("an old traveller")))
            }
            var choices = talks.map { question(text("Talk to \($0.talk.person ?? $0.fallback)"), to: $0.id) }
            let clueId = UUID()
            let clueName = story.scenes.clueName ?? text("The notice board")
            if telling.amount != .less { choices.append(question(text("Look into: \(clueName)"), to: clueId)) }
            choices.append(go(text("Go to \(location.name)"), to: approachId))

            add(id, village, [
                text("You arrive in \(village). \(inn) is the place to hear news, and \(location.name) is not far."),
                villageLink, choices.joined(separator: "\n")
            ])
            for (index, item) in talks.enumerated() {
                addTalk(
                    item.id, talk: item.talk, person: item.talk.person ?? item.fallback, back: id, location: location,
                    village: story.village, isSecond: index > 0
                )
            }
            guard telling.amount != .less else { return }
            add(clueId, clueName, [
                story.scenes.clueText ?? text("Between old notices somebody has scratched a warning about \(location.name)."),
                go(text("Back to \(village)"), to: id)
            ])
        }

        /// A conversation: questions to ask one after another, and from a medium story on something only told when persuaded.
        private mutating func addTalk(
            _ id: UUID, talk: AdventureTalk, person: String, back: UUID, location: AdventureOutline.Location,
            village home: AdventureStoryVillage?, isSecond: Bool
        ) {
            let plain: [AdventureTalk.Exchange] = [
                .init(question: text("What do you know about \(location.name)?"), answer: text("\"People keep away from it.\" \(location.summary)")),
                .init(question: text("Have you seen anything strange?"), answer: text("\"Lights at night, and people who go there and come back changed.\"")),
                .init(question: text("Who else can help us?"), answer: text("\"Nobody here will. You are on your own.\"")),
                .init(question: text("What is in it for us?"), answer: text("\"Whatever was left there belongs to whoever brings it out.\""))
            ]
            let wanted = telling.amount == .huge ? 4 : 3
            // Plain questions fill up what the writer did not give.
            let exchanges = Array((talk.exchanges + plain.dropFirst(talk.exchanges.count)).prefix(wanted))
            let answerIds = exchanges.map { _ in UUID() }
            let persuadeId = UUID(), secretId = UUID(), refusalId = UUID()
            let hasSecret = telling.amount != .less

            var lines = zip(exchanges, answerIds).map { question($0.question, to: $1) }
            if hasSecret { lines.append(question(text("Try to persuade \(person)"), to: persuadeId)) }
            lines.append(go(text("End the talk"), to: back))
            var parts = [talk.greeting ?? text("\(person) looks up and waits for your questions.")]
            if hasSecret { parts.append(text("There is more to be heard here, if you can persuade them.")) }
            parts.append(lines.joined(separator: "\n"))
            add(id, text("Talk with \(person)"), parts)

            let ask = go(text("Ask something else"), to: id)
            for (exchange, answerId) in zip(exchanges, answerIds) {
                add(answerId, "\(person): \(exchange.question)", [exchange.answer, ask])
            }
            guard hasSecret else { return }
            let clue = isSecond || location.clue.isEmpty ? text("\"Do not use the front door, and look under the floor.\"") : location.clue
            add(persuadeId, text("\(person): persuading"), [
                text("\(person) hesitates. There is something they are not saying."),
                check(.persuade, success: secretId, failure: refusalId)
            ])
            let secret = talk.secret ?? clue
            add(secretId, text("\(person): what they keep to themselves"), [secret, ask])
            // Refused: what they know has to be found out elsewhere.
            let searchId = UUID(), heardId = UUID(), unheardId = UUID()
            let village = home?.name ?? location.name
            let villageLink = home.map { map($0.name, $0.mapId, room: $0.innRoomId) } ?? ""
            let leave = go(text("Back to \(village)"), to: back)
            add(refusalId, text("\(person): no more"), [
                talk.refusal ?? text("\"I have said enough,\" and the talk turns to other things."),
                [go(text("Ask around elsewhere"), to: searchId), leave].joined(separator: "\n")
            ])
            add(searchId, text("\(person): asking around"), [
                text("Somebody else in \(village) must know it. You go from door to door."), villageLink,
                check(.perception, success: heardId, failure: unheardId)
            ])
            add(heardId, text("\(person): somebody talks"), [
                text("A child who saw it all tells you what you wanted to know."), secret, villageLink, leave
            ])
            add(unheardId, text("\(person): nobody talks"), [
                text("You ask until nightfall and learn nothing."), tired, villageLink, leave
            ])
        }

        /// The way in: a locked door, and from a medium story on a trap before it.
        private mutating func addApproach(_ id: UUID, to placeId: UUID, place: String, story: AdventureStoryPlace) {
            let entrance = story.village.map { map($0.name, $0.mapId, room: $0.placeRoomId) } ?? ""
            let approach = story.scenes.approach ?? text("You reach \(place). The way in lies before you.")
            let locked = text("The door is locked.")
            let quietId = UUID(), noticedId = UUID()
            var doorId = id
            if telling.amount == .less {
                add(id, text("At \(place)"), [approach, locked, entrance, check(.pickLock, success: quietId, failure: noticedId)])
            } else {
                doorId = UUID()
                let foundId = UUID(), sprungId = UUID()
                add(id, text("At \(place)"), [approach, entrance, check(.perception, success: foundId, failure: sprungId, harder: 1)])
                let toDoor = go(text("Go to the door"), to: doorId)
                add(foundId, text("\(place): a trap"), [
                    story.scenes.trapFound ?? text("You discover a trap in time and step around it."), entrance, toDoor
                ])
                add(sprungId, text("\(place): the trap"), [
                    story.scenes.trapSprung ?? text("A trap goes off and catches you. Take the damage your rules give for it."),
                    entrance, toDoor
                ])
                add(doorId, text("\(place): the door"), [locked, entrance, check(.pickLock, success: quietId, failure: noticedId)])
            }
            let inside = go(text("Go inside"), to: placeId)
            add(quietId, text("\(place): quietly in"), [
                story.scenes.quietEntry ?? text("The lock gives way without a sound."), entrance, inside
            ])
            addDetour(noticedId, inside: inside, entrance: entrance, place: place, story: story)
        }

        /// The lock holds: the party has to find the key or somebody who helps before it gets in.
        private mutating func addDetour(
            _ id: UUID, inside: String, entrance: String, place: String, story: AdventureStoryPlace
        ) {
            let village = story.village?.name ?? place
            let villageLink = story.village.map { map($0.name, $0.mapId, room: $0.innRoomId) } ?? ""
            let keyId = UUID(), keyFoundId = UUID(), keySlowId = UUID()
            let helpId = UUID(), helpedId = UUID(), aloneId = UUID()
            let ways = [go(text("Look for a key"), to: keyId), go(text("Get help in \(village)"), to: helpId)]
            add(id, text("\(place): the lock holds"), [
                text("The lock does not give, and your pick snaps. You need another way in."), entrance,
                ways.joined(separator: "\n")
            ])

            add(keyId, text("\(place): the key"), [
                text("Whoever comes and goes here will have hidden a key nearby. You search along the walls."), entrance,
                check(.perception, success: keyFoundId, failure: keySlowId)
            ])
            add(keyFoundId, text("\(place): the key is found"), [
                text("Under a flat stone lies the key. The door opens quietly."), entrance, inside
            ])
            add(keySlowId, text("\(place): a long search"), [
                text("You search for a long time before you find the key. Whoever is inside has heard you."), tired, entrance, inside
            ])

            add(helpId, text("\(place): help"), [
                text("Back in \(village) you look for somebody who can open that door."), villageLink,
                check(.persuade, success: helpedId, failure: aloneId)
            ])
            add(helpedId, text("\(place): help is given"), [
                text("The smith lends you a tool that opens the lock without a sound."), entrance, inside
            ])
            add(aloneId, text("\(place): on your own"), [
                text("Nobody wants to help you. You have to break the door."),
                story.scenes.noticed ?? text("The door groans loudly. Whoever is inside knows you are coming."), entrance, inside
            ])
        }

        /// What is found after the place, and the way on.
        private mutating func addAftermath(_ id: UUID, place: String, story: AdventureStoryPlace, onward: [String]) {
            let ways = onward.joined(separator: "\n")
            let leave = text("You leave \(place) behind.")
            let table = story.lootTable.map { loot($0) } ?? ""
            guard telling.amount != .less else {
                add(id, text("After \(place)"), [leave, table, ways])
                return
            }
            let foundId = UUID(), missedId = UUID()
            add(id, text("After \(place)"), [
                text("Before you leave: there may be more to find."), check(.perception, success: foundId, failure: missedId)
            ])
            add(foundId, text("\(place): the hidden stash"), [
                story.scenes.hiddenFound ?? text("Behind a loose stone you find a hidden stash."), table, ways
            ])
            add(missedId, text("\(place): nothing more"), [
                story.scenes.hiddenMissed ?? text("You find nothing more."), tired, leave, ways
            ])
        }
    }
}

#endif
