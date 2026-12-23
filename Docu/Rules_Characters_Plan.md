# Rules-driven Characters

Status 2026-12-23. Builds on `Character_Generator_Plan.md`.

## Decisions (user)

- Three tiers: **no model** (rules-correct, random), **on device** (meaningful: points and choices fit the class), **Private Cloud Compute** (also name, backstory, description).
- Rules stay readable `⚙` lines in Rule entries, with a step editor. No database schema change.
- A point pool links a Table with min–max rows.
- NPC level: foes around the party's level, may be a bit higher; other people by how important they are; a level the story demands wins. Monsters and animals still come from folders.
- Solo Game: every room is its own Adventure entry.
- Rule PDF import: "Make Tables" off still makes the Tables the rules link to.

## Lines

Existing: `pick`, `choose`, `spread N on A, B (min-max)`, `add`, `set`, `formula`, `blueprint`, `if Name = Value`.

New:

- `⚙ spread 20 on [Attributes](RPG://TABLES/…)` — point pool. Each row of the Table is one value: the name, and its limits as `4-8` in the text.
- `⚙ take Equipment from [Basic Kit](RPG://TABLES/…)` — all entries of the Table.

## Level-up

A Rule tagged `level-up`. Its lines are applied once for every level above 1:

- `spread` and pools add to what the Character has; a pool never passes its row's maximum.
- `pick`, `choose` and `take` add to the list the value holds, without repeating.
- The value named Level or Stufe gets the level.

## Advice (model tiers)

The model never changes the rules. It only says what it prefers: a weight per attribute, preferred options per choice, and on the richest tier a name and texts. Code spreads the points by the weights within the limits and takes a preferred option only when the rules offer it.

## Built (2026-12-23)

1. Import options: Adventure (Maps, Monsters & NPCs, Tables) and Rule (Tables, Monsters & NPCs).
2. Solo host pin, for that game only.
3. Engine: pool, take, level-up, advice (`CharacterRuleRun`, `CharacterRuleComposer`).
4. `CharacterAdvisor` and the generator screen: level, level-up Rule, concept with "Fit to Concept".
5. Step editor ("Edit Steps…"). The PDF import writes `pick`, or `spread` for a pool, for steps that link a Table.
6. Adventure generator: creation and level-up Rules in the questions, people built with them.
7. Solo rooms as Adventure entries (`🚪` line with a link to the room on the Map); older Solo Games read the Map as before.

## Not built or not verified

- Nothing was tried with a real model, a real rulebook or in the running app.
- The model that reads a Rule ("Read the Rule") does not write `spread` from a Table or `take`; add those in the step editor.
- A Foundry VTT import does not write action lines yet.
- Spells and items are not attached to the Character as entries of their own.
- The blueprint Character of a Rule is made from the first run; values added later are appended to each new Character.
