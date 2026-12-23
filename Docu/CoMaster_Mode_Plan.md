# Co-Master Mode

Requested 2026-12-21. Nothing built yet; this is the plan after the first round of questions.

## What the user asked for
- A wizard with **how long it should take (hours)** and the **party: characters with levels**.
- It generates a mini story (the Adventure Generator) with maps and **starts the game with it**.
- The **co-master invites the other players** and controls the story: reads the intro, reveals it, then follows the orders the app gives.
- The party decides to take the adventure and enters the map: *reveal map*. The co-master does **not** get the game master view; **everyone is a player** (fog, shown rooms only).
- **Open a door = show the room behind it.** **Staircase = go to the next floor.**
- **Monsters in a room: the party cannot go on into another room.** The co-master starts the battle. When the monsters are dead the battle ends. This goes on until the map is done, or the group quits.

## Decisions (user, 2026-12-21)
- **Host plays too.** The host device runs the `MasterController` (authority, protocol unchanged, see `simple-game-message-flow`) but shows the **player view**, has a Character and a pin, and gets a Co-Master panel with the next order and its buttons. The app never shows the host hidden rooms or hidden pins.
- **Party in the wizard:** number of players and one party level (1-20). They scale creature counts and monster values. No real Characters needed up front.
- **Hours -> places and size:** 1 h = 1 small place, 2 h = 2 medium, 3 h = 3 medium, 4 h = 3 large, 5 h = 4 large, 6 h = 5 large (6 / 9 / 14 rooms). The place and size questions go away in this wizard; the start place and the idea stay. (The party does not enter every room, so room count is not minutes per room.)
- **Fights:** monsters have **hit points** and a **defense value that the players can see**. **Players roll** their attack (the existing dice) and **report how much damage** they did; the monster loses that many hit points; at 0 it is dead; when no monster of the room is left the battle ends and the doors open again. The monsters' hit points stay hidden (the existing health bar shows how hurt a monster is).

## Decisions (user, third round, 2026-12-21)
- **Start:** a **third role card** on the game start screen (next to Master and Player).
- **Monster hit points stay hidden.** Players see the defense value.
- **Damage is entered by the co-master** in a new field of the Battle Round view (first version): the players roll and say the damage, the co-master types it in. **No player-to-master damage message** in this version. The Battle Round view shows the monster's stats (defense) to everyone, hit points only as the existing health bar.

## Decision (user, fourth round, 2026-12-21)
- **No generated stat values.** Hit Points and Defense differ by rule system, so the generator does not invent them; `CoMasterStatBlock` is removed. Library Characters keep their own values (the Battle Round reads them, shows defense, keeps HP hidden); generated creatures stay value-free and the co-master adds up the damage and marks them dead. Party level only scales how many creatures stand in a room. A character generator may come later.

## Not asked yet, decided here (shout if wrong)
- Only the **co-master clicks** story actions (reveal, door, stairs, battle). Players do not open doors on their own devices.
- The generated Adventure is saved in the library like any other; a Co-Master game can be started from it again.
- **Stairs (user, later the same day):** when a character uses the stairs the next floor's map is loaded. The map is switched for everyone and the party's pins are placed at the stairs of the new floor. I read "uses" as the co-master tapping the staircase for the party, like a door; if the pin walking onto the stairs should load it by itself, say so.
- **Intro (user, later the same day):** the co-master reads the intro aloud, so it is not revealed or shared. The panel only shows the text to read (the Adventure overview) with a "Done, party enters the map" button. No Adventure entry is shared.
- The panel text is built from the generated texts (Adventure overview/place entries, room entries); no extra model call during the game.

## Design
Modules keep their direction (GeneratorRPG <- MapRPG, CharacterRPG <- AdventureRPG <- GameRPG).

| Layer | Piece |
|---|---|
| AdventureRPG | `CoMasterSettings` (hours, players, level + the existing kind/tone/danger/start/idea/model/folders); `CoMasterPlan.places(forHours:)` (pure, tested); the wizard reuses `AdventureGeneratorModel` (outline review stays) and passes the party to the build. |
| CharacterRPG / GeneratorRPG | Creature count per room scales with party size and danger (`CoMasterPlan.creatureLimit`). No generated stat values. Existing library Characters keep their own values. |
| MapRPG | Pure `MapDoorNeighbours` (rooms a door touches, from the door polygon), `MapRoomGuard` (a room with live creature pins locks the doors out of it), stairs -> next map of `MapPlaceSaved.mapIds`. `GameController` gets `openDoorRevealingRoom`, `isRoomCleared`. |
| GameRPG | `MasterGameModel.isCoMaster` (the players see who the co-master is); host view = player view (`GameTableModel.isGameMaster` stays false for the host in this mode; same for the 2D viewer); `CoMasterDirector` (pure: state in -> current order + allowed actions out), `CoMasterPanel` view; automatic battle start/end through the existing Battle Round; damage report message from a player to the master. |

## Phases
(Phase 1 started 2026-12-21: `CoMasterPlan`/`CoMasterParty`/`CoMasterStatBlock` in AdventureRPG/CoMaster, `MapDoorRules` in MapRPG/Model, with tests; the director and stairs are still open.)
1. Pure core + tests: hours -> places, party scaling, stat blocks, door neighbours, room guard, director states (intro -> map -> room -> battle -> stairs -> done).
2. Wizard + generator: Co-Master wizard on the Adventure generator, creature counts capped by the party, auto start of the game after the build.
3. Game: `isCoMaster`, host player view, panel, door reveal + lock, stairs, battle start/end, quit.
4. Fights: Battle Round shows the defense value to everyone; new damage field (co-master) lowers the monster's hit points.
5. UI polish, German strings, all-platform build, simulator run.

## To find out while building (not known yet)
- How a staircase links two floor maps (separate maps in `MapPlaceSaved.mapIds`): where each pin goes on arrival, and how the current game map is switched for everyone.
- Where the damage field fits in the Battle Round card and how hit points are changed today (`hitPointsEntryId`, `setBattleValueEntry`).

## Status 2026-12-21 (later)
Built, uncommitted, all four platforms build:
- **Wizard:** `coMasterWizard(isPresented:root:onFinished:)` (AdventureRPG/CoMaster/CoMasterWizard.swift) reuses the generator sheet with hours, players and party level instead of places and size.
- **Start:** third role card `GameSetupRole.coMaster` + `CoMasterStartView` (new story with the wizard, or the Adventure chosen above when it has a story) -> `GameRoot.startCoMaster`.
- **No wire change:** the host alone knows it is a Co-Master game (`gameModel.coMaster`); the players see a normal game. (The `isCoMaster` flag of the first plan was dropped.)
- **Host screen:** `MasterGameScreen` with the map in the players' view (`gameCoMasterMapView`, interaction `.gameMaster` + display `.player`), door and room taps go to `CoMasterController`, 3D table switch ignored, `CoMasterPanel` overlay.
- **Battle:** the Battle Round gets a Damage row under the HP row (any game): the typed damage comes off the hit points, a foe at 0 falls. Generated creatures have no HP value: the co-master marks them dead by hand. Defense is read from the Character sheet the Battle Round already opens; no new Defense row.
- **Not done / not verified:** host's own Character and pin (use the existing table players), visionOS 3D table, running it in the simulator, two-device play, German strings reviewed by a human.

## Round 5 (2026-12-22): the story is a decision tree (solo adventure)
User: the Co-Master adventure is a gamebook. One start, several endings. Each step has text and 1-n choices ("order food", "speak to the host", "run away"); choosing one continues the story at another entry, so two runs can differ completely. On a map step the choices are fight or go back (sometimes only fight), the rooms to go to, and a staircase means the next floor. Import stores such an adventure and the Co-Master start screen offers it.

Decisions (asked): tree stored as normal Adventure entries with option links; the panel replaces the orders and nothing is shared with the players; map steps get their choices from the map rules plus the authored ways out; the generator writes trees and the PDF import turns gamebooks into trees.

Built (uncommitted):
- **Format** (`AdventureRPG/CoMaster/CoMasterTree.swift`): the first entry is the start. `→ [label](adventure entry link)` is a choice, `↩ [label](…)` a way out that is offered only while creatures of the room live, a line that is only a Map link makes the step a place (first Map = where the party enters, more Maps = other floors), everything else is the text. No choice = ending. The old linear `CoMasterStory` is gone.
- **Play** (`GameRPG/CoMaster`): `CoMasterDirector` (pure: phase + choices), `CoMasterController` (choices, doors, stairs, rooms as choices), `CoMasterPanel` (scrolling panel with the step's text and buttons). Rooms behind the doors of the party's room are choices ("Go to Room 2"), "Take the Stairs" when the room links to another floor of the step, the story's choices once no foe is alive. Creatures in the room: Start Battle plus the way out.
- **Generator** (`AdventureGeneratorTree`): start (hook + three choices) -> straight to the first place / "Looking around" scene -> first place / walk away; a step per place (up to three places in a row; from four places the second step has two to choose between); last place leads to the ending, every other place has a way out to "The party flees"; three endings (done, walked away, fled). `AdventureChoiceWriter` (model) writes the first decision's words, plain words in code fill gaps. Not for tests: `AdventureGeneratorWriters.choices` defaults to empty.
- **Import** (`AdventureGamebook`): at PDF import, an Adventure with at least ten numbered sections ("12", "Section 12", "Abschnitt 12") and a way on in half of them is converted: "turn to 112" / "gehe zu 112" sentences become choices, the introduction leads to section 1. Patterns for English and German only; not tried on a real gamebook PDF.
- Verified in the iPhone simulator with the real model: wizard -> tree with model-written start choices -> looking around -> map step -> rooms and stairs as choices.

## Round 6 (2026-12-22): renamed to "Solo Game"
User-facing name is now **Solo Game** (role card, "New Solo Game…", "Start Solo Game", wizard title). Behaviour is unchanged: the host starts the game as before, other players join over SharePlay or the local network, and only the host reads the story and controls it. The code keeps the `CoMaster` names (types, files, tests, this document).

## Round 7 (2026-12-22): output language picker
The Adventure generator (so also the Solo Game wizard, which is the same form) and the Map generator have an "Output Language" picker (`OutputLanguagePickerView`, default = app language). The language goes to every writer: outline, places, encounters, choices, ending, loot and the Map's room writer. Fixed words written by code (fallback texts like "Go to %@", "The party flees") stay in the app language.

## Round 8 (2026-12-22): the host plays on the player screen
Request: the Solo Game is more player than master, so it uses `PlayerGameScreen` (Character View, quick dice) and the story moves out of the floating panel into a **Story View** next to the Character View in the sidebar. Decisions (asked): player chrome plus host extras (join code and hosting status, Save and Quit alert, Battle Round for entering damage); the Story View shares the first sidebar slot with the Character View, one at a time; a Solo Game opens on the Story View.
- **Screen:** `GameRootView` sends a master game with `gameModel.coMaster` to `PlayerGameScreen(isSolo: true)`; `MasterGameScreen` no longer knows Solo. The map stays the one the story controls (`GameRootViewer` with `contentType: .master`, `gameCoMasterMapView`).
- **Sidebar:** `GameSidebarPrimaryView.views(isMaster:isSolo:)` lists Character View + Story View for a Solo Game. The Story View is the `.game` slot (`CoMasterStoryView`, was `CoMasterPanel`); `PlayerPrimarySidebarContent` picks it or the Character sheet by `showMainTab`. iOS: sidebar menu / iPad button column get "Story View" and "Battle Round" (`isSolo`), `BattleRoundSideOverlay` is in the second slot. macOS: `GameToolbarRole.solo` (host toolbar, Battle Round window button, Character/Story toggles in the sidebar menu).
- **Effects that must not depend on the Story View being visible** (`CoMasterStoryEffectsModifier`, on the screen): the battle ends by itself when the last foe is down; a blocked tap on the map (`model.notice`) opens the Story View so the reason is seen.
- **Quit:** `GameQuitAlertsModifier` (shared by `MasterGameScreen` and the Solo screen) offers "Save and Quit" for a hosted game.
- Verified in the simulator: iPhone 18 Pro (trailing and bottom layout, Story View, Battle Round), iPad Air 11-inch (button column, Character View, Story View, Start Battle, Battle Round), iPhone Duo (wizard to Story View). macOS, tvOS and visionOS only build. Not verified: macOS UI, a second device joining a Solo Game, the host's own pin.

## Round 9 (2026-12-22): room description, story language, door taps
- **Room description:** the Story View shows the room the party stands in under the step's text: its name and the first paragraph of its text (`CoMasterController.partyRoom(of:)`, `CoMasterPanelText.description(ofRoomContent:)`). The rest of a generated room's text (inventory, exits, loot, ceiling) is Map notes and stays out, or it pushes the buttons off the screen.
- **Language of the words around the story:** the buttons and notes ("Go to …", "Start Battle", notices, "The End") follow the language the story is written in, not the app's. An Adventure does not store the generator's output language, so `CoMasterStoryLanguage` detects it from the step texts (`NLLanguageRecognizer`, confidence 0.6, only languages the module has strings for, else the app's language) and `CoMasterGameModel.locale` carries it. `String(localized:locale:)` only formats, so `CoMasterPanelText` looks the words up in the `lproj` bundle of that language.
- **Door and room taps:** the Solo host's map shows the players' view (`displayMode == .player`), and `MapEditorSession.roomHitTargetsAreEnabled` required `.master`, so no door or room target existed. It now also allows a session with Solo actions (`actions.coMaster`). Verified on the iPad: a door of a room with living foes says "The way is blocked" in the Story View.
- **Restart:** the end step ("The End") has a "Restart" button (in the story's language). `GameRoot.restartCoMaster()` stops the game and starts it anew with the same Adventure, Character and supporter tier, so the maps are the Adventure's again and the story is at its first step. Players who joined have to join again. Verified on the iPhone simulator: Finish → The End → Restart shows the first step.
- **Rooms in the story's language:** a room the writing model left out kept the generator's own words, which are written in the app's language ("7. Pantry" with an English description in a German story, also "Exits", "Inventory", floor names). The Adventure generator's language now carries into the place: `MapGeneratorLanguage` (task-local lproj bundle) makes the offline names, descriptions, inventories and entry labels follow it, English when the module has no words for it. `MapPlaceDraft.languageCode` keeps it until the maps are saved. `MapRoomWriter` also asks the on-device model a second time for the rooms the first round skipped. Maps generated before this stay as they are.
- **Tables of the story:** a Table linked in the text of a step (the "Loot to roll: …" of the ending) is read into `CoMasterTree.Node.tables`; the Story View shows a "Roll <Table>" button for it (in the story's language) that shows the Table as any game does (`CoMasterController.showTable`: share + `MasterController.show`), where the host generates. On a compact iPhone the story steps aside so the Table is visible; the book button brings it back. Verified on the iPhone simulator up to the Table showing; the Generate button of the Table was not tapped.

## Round 10 (2026-12-22): rooms with things to do
User: the story was a map, a fight and "go on"; it lacked searching, loot on the bodies, listening at a door and risks, as in the old gamebooks. Decided with the user: search buttons in the room, per-room choices on the map, risks decided by a dice roll, one extra writer call per place.
- **Format:** the entry of a room carries the lines `🔍 <text>` (search the room), `💀 <text>` (the bodies, after the fight), `👂 <text>` (heard at the room's door, before it is opened) and `🎲 <label> | <success> | <failure>` (a risk). `CoMasterRoomActions` (AdventureRPG) reads and writes them; the first paragraph stays the description.
- **Generator:** `AdventureRoomStoryWriter` (GeneratorRPG) writes them for the non-passage rooms of a place in one request per chunk of rooms (bodies and listening only for rooms with creatures, a risk for about every second room). Where the model wrote nothing, `AdventureRoomStoryAssembler` writes plain sentences in the story's language (search: the room's loot and needed item; bodies; listening: the creatures' names). Angle brackets the small model keeps from the layout are removed.
- **Game:** a free room (no living creature) offers, before the doors: "Search the room", "Search the bodies", the room's risk, and "Listen at the door to X" for each door to a room not opened yet that has a listening text. Each is done once (`CoMasterGameModel.isDone/record`); what the party finds is shown in the Story View under the room's text. The host's d20 is rolled by the app (`CoMasterController.perform(_:roll:in:)`): 11 or more works (`CoMasterRoomActions.successRoll`); the failure is a text only, nothing on the map changes.
- **Not done:** side routes between places, rooms without a fight as their own steps, consequences of a failed risk (alerted foes), flags. Adventures made before this have none of the lines: their rooms stay as they were.

## Round 11 (2026-12-22): everything a generated Adventure makes is filed and described
User: the generator makes many item types; all of them belong in a folder named like the Adventure, with a description and tags written by the model in the output language picked in the generator. Same for the Solo Game (it uses the same `generateAdventure`).
- **Folders** named like the Adventure, one per module: Characters (was "Generated: <title>"), the loot Table (`addLootTable(folderName:)`), the Maps (`MapRootModel.fileGeneratedMaps`) and the Photos of the map pictures (`PhotoRootModel.fileImportedPhotos(minimumCount: 1)`). The Adventure itself is not filed.
- **Describing** (last step of the run, progress "Describing what was made (n of m)…"): `AdventureGeneratorWriters.describe` runs `ImportedSummaryExtractor` (the "Extract Information" of the PDF imports, `pdfName: nil` = no source note) on the Table, the Maps, the new Characters and the Adventure with `settings.language`. Characters have no values, so `CharacterRootModel.generatedSummaryExtractor(story:)` gives the model their name, the generator's description and the story. The Photos copy the description and tags of their Map (`MapRootModel.copyDescriptions(ofMaps:)`), no image analysis.
- **Best effort:** an item the model fails on keeps the generator's text and gets no tags (2 of 4 new Characters in one simulator run). Without Apple Intelligence nothing is described.
