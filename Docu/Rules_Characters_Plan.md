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

## Level and body height (2026-12-24)

- `ValueModel.level` (default 1) and `ValueModel.bodyHeight` (default "140-210", the normal size; a height or a range in centimeters) are properties of the Character, edited in its header editor. The editor shows cm or ft (the region's unit until one is chosen) and has the size categories Tiny to Giant as a segmented control (`CreatureSize`; the largest is labelled "Giant").
- A Character stored without them reads them once from its sheet and its groups (`CharacterSheetTraits`: Level/Stufe, else CR/HG; Height/Größe, else Size). Stored empty means unread: rows from before, older packages and devices, Foundry actors (read right after the import). PDF imports and "Character with entries" read at creation. Older packages are read at the next launch.
- Map pins read `bodyHeight` only. Left at the normal range it counts as not set: the pin's own size gives the height.
- "Level Up…" in a Character's context menu runs a `level-up` Rule once on the Character: review first, then "Apply". Only the base of a number changes; an amount for a calculated value goes on top of its formula (`…*2+10` becomes `…*2+12`), and `set` leaves a formula alone.
- The global level search and the generators read `level`, not sheet entries.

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
