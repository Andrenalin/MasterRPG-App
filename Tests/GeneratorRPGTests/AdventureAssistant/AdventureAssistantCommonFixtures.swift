// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// The questions a game master asks all the time at the table: names, places, backgrounds, a story,
/// the reason for something in the world, a description of a group, and the contents of a room.
/// Most are phrased the way people type them (short, lowercase, as a question or an order), in
/// English and German. A mix of requests with and without existing entries.
extension AdventureAssistantFixture {
    /// Requests typed into the composer.
    static let commonRequests: [AdventureAssistantFixture] = [
        dwarvenNames, locationsToVisit, alchemistBackground, villageStory, threeTemples, banditsOnTheRoad,
        tavernAndOwner, villainGoal, magicItemWithDrawback, freedPrisoner, casualRumors, cityArrival,
        zwergennamen, orteFuerSpieler, alchemistHintergrund, dreiTempel, haendlerMitGeheimnis
    ]

    /// "Refine and expand" of entries game masters write: a room, an NPC, a rumor, a place, a name
    /// without text and a very long text.
    static let commonRefinements: [AdventureAssistantFixture] = [
        refineDungeonRoom, refineDungeonRoomGerman, refineInnkeeper, refineRumor, refineWatchtower,
        refineNameOnly, refineLongChronicle
    ]

    private static let brindle = Entry(
        name: "Town of Brindle",
        content: "A market town on the river Brin. It has a temple of the sun, one of the moon and one of the river."
    )

    private static let rabenstein = Entry(
        name: "Das Dorf Rabenstein",
        content: "Ein Dorf am Waldrand. Seit dem Frühling verschwinden dort Kinder."
    )

    private static let brindleDe = Entry(
        name: "Die Stadt Brindle",
        content: "Eine Marktstadt am Fluss Brin. Sie hat einen Tempel der Sonne, einen des Mondes und einen des Flusses."
    )

    // MARK: - Typed requests, English

    static let dwarvenNames = AdventureAssistantFixture(
        name: "A few dwarven names",
        adventureName: "The Iron Hold",
        existingEntries: [],
        request: .prompt("Give me a few dwarven names."),
        language: .english,
        expectation: AssistantPromptExpectation(minimumEntries: 1, maximumEntries: 8)
    )

    static let locationsToVisit = AdventureAssistantFixture(
        name: "Locations where the PCs can go",
        adventureName: "The Drowned Light",
        existingEntries: [saltmere],
        request: .prompt("I need a few locations where the PCs can go."),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 2,
            maximumEntries: 6,
            conceptGroups: [["harbor", "harbour", "saltmere", "sea", "coast", "cliff", "tide", "lighthouse", "village", "ship", "port"]]
        )
    )

    static let alchemistBackground = AdventureAssistantFixture(
        name: "An alchemist background",
        adventureName: "The Gilded Quarter",
        existingEntries: [],
        request: .prompt("Create an alchemist background."),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: 4,
            conceptGroups: [["alchemist", "alchemy", "potion", "elixir", "reagent", "laboratory"]]
        )
    )

    static let villageStory = AdventureAssistantFixture(
        name: "A story about the village",
        adventureName: "The Drowned Light",
        existingEntries: [saltmere],
        request: .prompt("Tell a story about the village."),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["saltmere", "village", "harbor", "fishing", "tide", "cliff"]]
        )
    )

    static let threeTemples = AdventureAssistantFixture(
        name: "Why the town has three temples",
        adventureName: "The Three Faiths of Brindle",
        existingEntries: [brindle],
        request: .prompt("Why does the town have three temples?"),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [
                ["temple"],
                ["god", "deity", "faith", "priest", "worship", "religion", "shrine", "sun", "moon"]
            ]
        )
    )

    static let banditsOnTheRoad = AdventureAssistantFixture(
        name: "Bandits on the road",
        adventureName: "The Drowned Light",
        existingEntries: [saltmere],
        request: .prompt("Bandits are on the road. Create a description of them."),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["bandit", "outlaw", "robber", "highwaymen", "brigand"]]
        )
    )

    static let tavernAndOwner = AdventureAssistantFixture(
        name: "A tavern and its owner",
        adventureName: "The Drowned Light",
        existingEntries: [saltmere],
        request: .prompt("Name a tavern and its owner."),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: 4,
            conceptGroups: [["tavern", "inn", "pub", "alehouse"]]
        )
    )

    static let villainGoal = AdventureAssistantFixture(
        name: "What the villain wants",
        adventureName: "The Sunken Bell",
        existingEntries: [saltmere, captain],
        request: .prompt("What does the villain want?"),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: 4,
            conceptGroups: [["wants", "goal", "plan", "scheme", "seeks", "ambition", "desire", "aim"]]
        )
    )

    static let magicItemWithDrawback = AdventureAssistantFixture(
        name: "A magic item with a drawback",
        adventureName: "The Iron Hold",
        existingEntries: [],
        request: .prompt("Create a magic item with a drawback."),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: 3,
            conceptGroups: [["curse", "drawback", "price", "cost", "side effect", "toll", "downside", "backfire"]]
        )
    )

    static let freedPrisoner = AdventureAssistantFixture(
        name: "What a freed prisoner tells the party",
        adventureName: "The Sunken Bell",
        existingEntries: [saltmere, captain],
        request: .prompt("The party just freed a prisoner called Mara who knows about the cult. What does she tell them?"),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: 4,
            conceptGroups: [["mara"], ["cult"]]
        )
    )

    static let casualRumors = AdventureAssistantFixture(
        name: "Casually typed rumors",
        adventureName: "The Iron Hold",
        existingEntries: [],
        request: .prompt("gimme 3 rumors about the mine"),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 2,
            maximumEntries: 5,
            conceptGroups: [["mine", "mining", "miner", "shaft", "tunnel"]]
        )
    )

    static let cityArrival = AdventureAssistantFixture(
        name: "The party's arrival in the city",
        adventureName: "The Gilded Quarter",
        existingEntries: [],
        request: .prompt("Describe the party's arrival in the city."),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: 3,
            conceptGroups: [["city", "gate", "street", "market", "wall"]]
        )
    )

    // MARK: - Typed requests, German

    static let zwergennamen = AdventureAssistantFixture(
        name: "Ein paar Zwergennamen",
        adventureName: "Die Eisenfeste",
        existingEntries: [],
        request: .prompt("Gib mir ein paar Zwergennamen."),
        language: .german,
        expectation: AssistantPromptExpectation(minimumEntries: 1, maximumEntries: 8)
    )

    static let orteFuerSpieler = AdventureAssistantFixture(
        name: "Orte, die die Spieler besuchen können",
        adventureName: "Der Fluch von Rabenstein",
        existingEntries: [rabenstein],
        request: .prompt("Ich brauche ein paar Orte, die die Spieler besuchen können."),
        language: .german,
        expectation: AssistantPromptExpectation(
            minimumEntries: 2,
            maximumEntries: 6,
            conceptGroups: [["rabenstein", "dorf", "wald", "friedhof", "mühle", "ruine", "kapelle", "höhle", "hof"]]
        )
    )

    static let alchemistHintergrund = AdventureAssistantFixture(
        name: "Hintergrund eines Alchemisten",
        adventureName: "Das Goldene Viertel",
        existingEntries: [],
        request: .prompt("Erstelle einen Hintergrund für einen Alchemisten."),
        language: .german,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: 4,
            conceptGroups: [["alchemist", "alchemie", "trank", "tränke", "elixier"]]
        )
    )

    static let dreiTempel = AdventureAssistantFixture(
        name: "Warum die Stadt drei Tempel hat",
        adventureName: "Die drei Glauben von Brindle",
        existingEntries: [brindleDe],
        request: .prompt("Warum hat die Stadt drei Tempel?"),
        language: .german,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["tempel"], ["gott", "götter", "göttin", "glaube", "priester", "kult", "sonne", "mond"]]
        )
    )

    static let haendlerMitGeheimnis = AdventureAssistantFixture(
        name: "Ein Händler mit einem Geheimnis",
        adventureName: "Der Fluch von Rabenstein",
        existingEntries: [rabenstein],
        request: .prompt("Erstelle einen Händler mit einem Geheimnis."),
        language: .german,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: 3,
            conceptGroups: [["händler"], ["geheimnis"]]
        )
    )

    // MARK: - Refinements

    static let refineDungeonRoom = AdventureAssistantFixture(
        name: "Refine: what is in the dungeon room",
        adventureName: "The Iron Hold",
        existingEntries: [],
        request: .refine(Entry(name: "Dungeon, room 3", content: "A damp stone room behind an iron door.")),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["room", "chamber", "cell", "vault", "door"]]
        )
    )

    static let refineDungeonRoomGerman = AdventureAssistantFixture(
        name: "Refine: Was ist im Raum des Verlieses",
        adventureName: "Die Eisenfeste",
        existingEntries: [],
        request: .refine(Entry(name: "Verlies, Raum 2", content: "Ein feuchter Raum hinter einer Eisentür.")),
        language: .german,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["raum", "kammer", "zelle", "verlies", "tür"]]
        )
    )

    static let refineInnkeeper = AdventureAssistantFixture(
        name: "Refine: an innkeeper",
        adventureName: "The Drowned Light",
        existingEntries: [saltmere, captain],
        request: .refine(Entry(name: "Innkeeper Bram", content: "A nervous innkeeper who owes money to the wrong people.")),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["bram", "innkeeper"]]
        )
    )

    static let refineRumor = AdventureAssistantFixture(
        name: "Refine: a rumor",
        adventureName: "The Drowned Light",
        existingEntries: [saltmere],
        request: .refine(Entry(name: "Rumor: the well is cursed", content: "Villagers say the water turned black after the last full moon.")),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["well", "water"]]
        )
    )

    static let refineWatchtower = AdventureAssistantFixture(
        name: "Refine: a place",
        adventureName: "The Drowned Light",
        existingEntries: [saltmere],
        request: .refine(Entry(name: "Abandoned watchtower", content: "It overlooks the coast road. Nobody goes there anymore.")),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["watchtower", "tower"]]
        )
    )

    /// A new entry that only has a name so far.
    static let refineNameOnly = AdventureAssistantFixture(
        name: "Refine: an entry without text",
        adventureName: "The Drowned Light",
        existingEntries: [saltmere],
        request: .refine(Entry(name: "Haunted cellar", content: "")),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["cellar"]]
        )
    )

    /// A pasted chronicle longer than the request limit: the refine message is cut, and the answer
    /// must still come, from the part that fits.
    static let refineLongChronicle = AdventureAssistantFixture(
        name: "Refine: a very long entry",
        adventureName: "The Drowned Light",
        existingEntries: [],
        request: .refine(Entry(
            name: "Chronicle of Saltmere",
            content: String(
                repeating: "In the year of the red tide the fishermen of Saltmere lost three boats and the harbor master his voice. ",
                count: 40
            )
        )),
        language: .english,
        expectation: AssistantPromptExpectation(
            minimumEntries: 1,
            maximumEntries: AssistantPromptExpectation.openEndedMaximumEntries,
            conceptGroups: [["saltmere", "tide", "harbor", "fisherm"]]
        )
    )
}

#endif
