# Adventure Generator ("New Adventure from Generator…")

Requested 2026-12-21. Adventure list "+" menu → wizard → new Adventure + Maps + Characters + one loot Table.

## Decisions (user, 2026-12-21)
- **Outline review first**: questions → model writes an outline → you edit/remove/re-roll locations → only then maps, pins, texts are made.
- **No fitting Character → create a simple Character** (name + description, no stat values) in a new folder "Generated – <adventure>". Never a pin without a Character.
- **Loot**: a "Loot" line in the room entry (plot items marked) plus ONE rollable loot Table per adventure, linked from rooms with minor loot.
- **Pins hidden** (`isShown = false`), entries: overview/hook, one per location (map link, NPCs, clue), "Ending". Room details stay in the Map's room entries (they link the Character and the Table).
- **Model choice**: On-Device or Private Cloud Compute, picked by the user in the questions (no silent escalation). Feature is disabled when neither is available. Output language = app language.
- Monsters/NPCs only from the Character folders the user picks (the folder picker lists Character folders with counts).

## People, template and quality (2026-12-25)

- **Template** (user): one Character whose entries, groups, formulas and dice every new person, monster and animal gets. A Creation Rule fills the values of people; all other values stay empty.
- **AI** (user): no "No AI" here. The adventure's model also makes the people: it spreads the points and writes their story, in the adventure's language.
- **Story people:** with a Rule or template, the names in a place's "Foes and People" line stand in a room even when the encounter answer left them out.
- **Person or creature:** the model is asked about every new one it called a person, mixed or left open. Its own "New:" field is not reliable.
- **Places:** when the outline has fewer than asked for, the missing ones are requested one by one.
- **Checks:** `AdventureGeneratorEvaluationTests` (on device, `TEST_RUNNER_ADVENTURE_GENERATOR_EVAL=1`, `_RUNS`) in `AdventureRPGTests`, on the DS4 Rule with a template.

## Design
Modules keep their direction: GeneratorRPG (models, no Map/Character knowledge) ← MapRPG, CharacterRPG, TableRPG ← AdventureRPG (orchestration, UI).

| Layer | Piece |
|---|---|
| GeneratorRPG | `AdventureOutlineWriter` (title, hook, locations `place kind | name | what happens | foes | clue`, ending), `AdventureEncounterWriter` (per location, per room: creatures from numbered candidates or new ones, loot, plot item/clue), `AdventureLootWriter` (12 table entries), `AdventureWriterModel` (`.onDevice` / `.privateCloud`), `CreatureCandidateRanker` (pure: theme words vs name/tags/description, seeded tie break, max 20 per request — the on-device context is small). Text-line answers like `MapRoomWriter` (permissive guardrails), parsers validate against the allowed lists. |
| MapRPG | public facade: `MapPlaceRequest` (purpose by English name, rooms, floors, cellar, condition, idea, seed), `MapRootModel.generatePlace` → writes room texts with the chosen model, saves the maps via `saveGeneratedMap` (refactored to return every map and its rooms) and calls a `decorate` closure per map before the save, so pins and extra room text are saved with the map. `MapRoomWriter` gets a model preference (default unchanged: on-device → PCC). |
| CharacterRPG | `characterFolders()` (id, name, count), `creatureCandidates(inFolders:)`, `addGeneratedCreatures` (folder + simple Characters). |
| TableRPG | `addLootTable(name:entries:)`. |
| AdventureRPG | `AdventureGeneratorSettings`/enums (type, tone, danger, locations, start place, idea, model, folders), `AdventureGeneratorModel` (phases asking → outlining → reviewing → building → finished/failed), steps struct for tests, `AdventureRootModel+Generator` (the build), wizard views, presentation modifier + menu choice. |

## Phases
1. GeneratorRPG writers + parsers + ranker + unit tests.
2. MapRPG facade (`generatePlace`), Character/Table hooks, tests.
3. AdventureRPG model + build + tests.
4. Wizard UI, menu entry, localization (de), build all platforms, simulator run.
5. Opt-in eval (`AdventureGeneratorEvaluationTests`) once the prompts exist.
