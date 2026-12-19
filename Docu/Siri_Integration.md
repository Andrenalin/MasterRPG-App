# Siri integration (iOS 27.3: tools, generable entities, skills)

Siri's model can call App Intents as tools, fill their parameters, write plain values itself and follow
instructions the app ships. This file records what MasterRPG adopted, what it left out and why.
Not verified with Siri on a device: the analyzer and the build check the metadata, not how Siri uses it.

## Availability
The app deploys to the 26 releases, so the existing intents stay as they are and become tools in a
gated extension (`@available(iOS 27.3, macOS 27.3, visionOS 27.3, *) extension X: ToolIntent {}`) in
`Modules/<Module>/Intent/<Module>ToolIntents.swift`. They keep working in Shortcuts and Spotlight on the
26 and 27.0 releases. New intents and generable entities exist on 27.3 and later only
(`@AppIntent(.tool)`, `@AppEntity(.generable)`). tvOS has no intents.

## Tools (30 of at most 40)
| Module | Tools |
|---|---|
| Dice | Roll Dice, Roll Dice Expression, Roll Specific Dice |
| Table | Roll on Table, Create Table, Add Table Row, **Create Random Table** (new) |
| Game | Next Turn, Next Round, End Battle, Stop Game |
| Audio | Play Audio, Pause Audio, Resume Audio, Next Track |
| Adventure | Create Adventure, Append Section to Adventure, Update Adventure, Start Adventure Game, **Create Adventure Outline** (new) |
| Character | Create Character, Add Character Entry, Change Character Value, Update Character, **Create Character with Traits** (new) |
| Map | Create Map, Add Map Room |
| Rule | Create Rule, Add Rule Section |
| Generator | Run Generator |

Not tools, on purpose:
- Search, Open and `FindByLevel`/`Navigate`: Siri finds entities itself through Spotlight (`IndexedEntity`)
  and opens the app through the schema Open intents. A search tool would duplicate that.
- Delete intents: they move items to the trash and need unlocking. Siri deleting a campaign is rare;
  add them when asked (ten free slots).
- Update/Add intents of Photo, Pdf, Space, Audio library, Weather, Dice and the other Update intents,
  Join Game, Show Last Roll (returns only a dialog): rarely asked for by voice. Free slots are left.

## Generable entities
`AdventureSectionDraft`, `TableRowDraft` and `CharacterEntryDraft` are plain values the model writes from
what the game master said ("a tavern brawl, then the cellar with the rats"). Each is used by one new tool
that creates the item with all its sections, rows or entries in one step, instead of one question per
entry. The tools refuse an empty list and more than 40 sections, 100 rows or 40 entries with a request
for a shorter list, and trim and skip blank drafts. Items are saved to the library also during a game,
like the other Create intents.

## Skills (`Resources/Skills.skillsbundle`, MasterRPG and MasterMac)
`run-battle`, `roll-dice`, `track-characters`, `prepare-session`, `play-scene-audio`: which tool answers
which spoken request, when to ask instead of guessing, and what not to do (end a battle on a hunch, invent
a roll, save a generated idea unasked). A skill never restates a tool's own metadata. Skill names must
stay unique across the app and its frameworks, and `name` must match the directory.

## Metadata
Every tool parameter has a description (`SMA202` is clean). Run the advisor after changes:

```sh
xcodebuild -workspace MasterRPG.xcworkspace -scheme MasterRPG -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
Scripts/check_siri_metadata.sh <DerivedData>/Build/Products/Debug-iphonesimulator/MasterRPG.app
```

Accepted findings:
- `SMA203` (entity properties without description, 8 item entities): `description:` on `@Property` and
  `@ComputedProperty` needs 27.3 and does not compile with the 26.0 deployment target (checked with
  `swiftc -target arm64-apple-ios26.0-simulator`). Add them, and `visibility:` where a property must
  stay hidden, when the deployment target reaches 27.3. Nothing on the entities is sensitive today.
- `SMA604` (`IntentDiceType` cases D4 to D100): the names are the dice names players say.
- `SMA701` (Add Character Entry, Add Rule Section, Play Audio, Resume Audio): the titles resemble the journal, reminders and audio schemas. The descriptions say how the
  intents differ (role-playing character sheet, rules library, the app's own audio player). The schemas
  do not fit, and renaming titles would change what Shortcuts users see.
- `SMA102`: only reports the tool count.

## Open
- Item entity queries conform to `EnumerableEntityQuery` next to `IndexedEntity` (`ItemEntityQuery`).
  Apple's guidance for tools is one mechanism, not both, because the enumerable query runs app code on
  every lookup. Dropping it changes the Shortcuts pickers and the 26 releases; not done without a
  decision.
- `RelevantEntities` (27.0) is for playable media in Now Playing and workout contexts. The audio library
  is scene sound, not a media catalog, so it is not adopted.
- German strings were added for every new string; Thai is missing (Xcode shows them as new).
