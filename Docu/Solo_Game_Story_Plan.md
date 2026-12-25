# Solo Game: a richer story (2026-12-25)

The generated decision tree was too simple: one step per place, a map to clear, done. This plan makes it a travelling story
with conversations, checks and loot, as plain Adventure entries that can be edited and exported.

## User decisions
- Checks are asked for, never rolled by the app: "Pick Lock: hard", then **Success** or **Failure**.
- Travel: one region (landscape) map is the world. Each place is a village or site on it with its own village map; its
  buildings open the room maps.
- Loot: Tables of ticked Table folders first, else new Tables, one per place.
- Wizard option **Story**: less, medium, huge.
- Conversations: 3-4 questions, ask any of them one after another, some answers need a check, then leave.

## Story lines in entries (`CoMasterTree`)
| Line | Meaning |
|---|---|
| `→ [label](entry)` | a choice (as before) |
| `↩ [label](entry)` | a way out of a fight (as before) |
| `❓ [question](entry)` | a question: offered until it was asked |
| `🎯 Skill: difficulty` | starts a check |
| `✅ [label](entry)` / `❌ [label](entry)` | where the check of the line above leads |
| `[Map](RPG://MAPS/0/<map>/<room>)` | the step happens there |
| `[Loot](RPG://TABLES/0/<table>)` in the text | a Table the host can show |

Room entries keep `🔍 💀 👂 🎲`; `🎲 label | success | failure` is now decided at the table, not rolled.

## Steps
1. Format and play: `CoMasterTree`, `CoMasterDirector`, controller, Story View.
2. World: region map, villages, room maps with the drill-down ids; travelling reveals the hexes of the way.
3. Content: story length, writers for conversations, checks and road events with plain fallbacks, the tree builder.
4. Loot Tables: wizard folders, matching, new Tables per place.
5. Export test, evaluation (`SoloStoryEvaluationTests`), simulator run.

## As built
- World: `MapRootModel.planWorld` / `saveWorld` (`MapRootModel+World.swift`). Ids are fixed before saving, so the entries
  link every map. A region has as many settlements as places (`MapLandscapeSettings.wantedSettlements`, at most 8).
- Travel reveals the hexes around the goal and along the straight way there (`MapHexTravel`).
- Story: `AdventureGeneratorTree` builds the steps; code picks every skill and difficulty (from the Danger setting).
- Words: `AdventureStoryWriter` (conversation, scenes). It asks a second time when the answer is thin or in the wrong
  language, and never takes text in another language; plain sentences fill every gap.
- Loot: `AdventureLootMatcher` picks from the ticked Table folders, else a new Table per place.
- On-device model quirks met: labels followed by a dash or alone on their line, translated labels, English answers when a
  role is described in English.
