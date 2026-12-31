# Rules-driven Characters

Status 2026-12-24 (typed steps, see below). Builds on `Character_Generator_Plan.md`.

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

- `ValueModel.level` (default 1) and `ValueModel.bodyHeight` (default "140-210", the normal size; a height or a range in centimeters) are properties of the Character, edited in the Character's view (not in the header editor). The height is one value or a range ("Fixed | Range"), shown in cm or ft and inches (the region's unit until one is chosen), with the size categories Tiny to Giant as a segmented control (`CreatureSize`; the largest is labelled "Giant"): in Range a size fills its range, in Fixed the middle of it.
- A Character stored without them reads them once from its sheet and its groups (`CharacterSheetTraits`: Level/Stufe, else CR/HG; Height/Größe, else Size). Stored empty means unread: rows from before, older packages and devices, Foundry actors (read right after the import). PDF imports and "Character with entries" read at creation. Older packages are read at the next launch.
- Map pins read `bodyHeight` only. Left at the normal range it counts as not set: the pin's own size gives the height.
- "Level Up…", offered by the level's "+" in a Character's view, runs a `level-up` Rule once on the Character: review first, then "Apply". Only the base of a number changes; an amount for a calculated value goes on top of its formula (`…*2+10` becomes `…*2+12`), and `set` leaves a formula alone.
- The global level search and the generators read `level`, not sheet entries.

## Advice (model tiers)

The model never changes the rules. It only says what it prefers: a weight per attribute, preferred options per choice, and on the richest tier a name and texts. Code spreads the points by the weights within the limits and takes a preferred option only when the rules offer it.

## Typed steps (2026-12-24)

Replaces the ⚙ lines of the sections above ("Lines", "Level-up"), and the decision "no database schema change". The entry text is plain words again; what a step does is `RuleEntryModel.step` (`RuleStep`, CoreRPG).

### Storage

- One entry, one step. Core Data: `RPGRuleEntry.step` (optional String, the CRDT register as JSON). **CloudKit: deploy the field `CD_step` on the record type `CD_RPGRuleEntry` to production.**
- Packages and game transfers carry `step` only once it was set, so entries without one encode as before. A kind a newer build made is left out of a package and kept untouched in the store.
- The Table and blueprint links of a step are links of the Rule: link register, export, repair, collect and the import review follow them. Duplicate, merge and search include the step.

### Kinds

| Kind | What it does |
|---|---|
| `choice` | `count` of the options and Table rows become the value; `countFrom` takes as many as a point value holds and spends them (talent points); `sumsToLevel` takes entries whose levels add up to the Character's level (new spells); `isOptional` may stay open (hero class) |
| `take` | every option and row is added |
| `spread` / `pool` | points over named values, or over the rows of a Table with limits |
| `add`, `set`, `formula` | bonus to one of the names, fixed value, calculated value |
| `spend` | points of a value buy one more of a value each at its cost, with a highest value; unspent points are kept |
| `blueprint`, `group` | the pattern Character; only its sub-steps |

Every step has conditions (all must hold; `=`, `≥`, `≤`) and levels (from, to, every n-th). The entries under a `choice` or `take` are its **sub-steps**: they run once for each entry chosen or taken, `{entry}` stands for its name, and the value `entry` can be used in a condition. The entries under any other entry run once, with its conditions.

Table rows: `Name 4 (III)` in a name, or a first line `KRI 4 (III), SPÄ 1 (III)` (who may take it, from which level, how often), or `Stufe 3` (level of a spell). A short class name stands for the class of the Character it starts, else has its letters in order.

### Entries that are values with a rank (2026-12-27)

A `choice` can be set to "Each entry is a value with its rank" (`RuleStep.entriesAreValues`, stored in the step's JSON only when set; no new CloudKit field). Meant for talents:

- Every entry chosen is an entry of the Character: its name links to the Table entry, its number is the rank. No list under the step's name is written.
- The rank held comes from that number. A list that an earlier Rule kept ("Abklingen III") counts too, whichever is higher.
- The highest rank and the level of each class come from the row's first line (`ZAW 4 (V), ERZ 10 (X): …`).
- A new entry goes into the Character's group with the step's name, when it has one.
- A sub-step is not needed for the rank; one that adds 1 to `{entry}` would count twice.

The setting is off for existing Rules, and "New Rule from PDF" and "Read the Rule" do not set it: turn it on in "Edit Steps…". Reading a Rule again replaces its steps and drops it.

The classes of a Table are now also those of a Character whose value is named Klasse, Class, Heldenklasse or Hero Class when no step of the Rule names it.

### Older Rules

`RuleStepMigration` reads ⚙ lines once (at launch, when a Rule is shown and when the generator reads it): one line becomes the entry's step, several become sub-entries of a group with ids that are the same on every device. A line that is not understood stays in the text.

### Why level-up did not work

The import only wrote `pick` or `spread` lines for steps that linked a Table: a level-up Rule got nothing for its sentences (+2 LP, +1 TP, costs, talents, spells), or a pick from the experience table. "Level Up" had no "Read the Rule", the model's instructions were about creation only, and the lines could not express costs, talent points or spells by level.

### "New Rule from PDF"

`RulePdfStepDeriver` (GeneratorRPG) reads the steps from the book itself, without a model: choices from short Tables, the class of spell casters, point spreads with their limits, bonus and ability Tables, gains of points, money, start values, formulas, the learning-point cost grid by class with the highest values, talents (from the Table whose rows name classes and ranks), spells by class and level (read from the spell boxes into new Tables), and hero classes (a new Table). The model (or the headings) still gives the words; a derived step goes on the entry that covers its paragraph, several as sub-entries.

Tried on Dungeonslayers 4 (`RulePdfBookTests`): all creation and level-up steps above are found. Known gaps of the reading: a few spell names are lost or joined where the two-column boxes break ("Magie Magisches Schloss"), one hero class is missing, race bonuses to the highest value are not modelled (class bonuses are), buying languages with 1 LP is not a step, the starting kit is a sentence and not taken, spells get no values of their own (add a sub-step with a formula for that), and equipment and talent effects are not applied.

### Editors

- "Edit Steps…" (generator, Level Up and a Rule's own view): the steps as a tree, each with an editor for its kind, conditions, levels and sub-steps.
- A Rule's view lists its typed steps.
- Level and body height are shown and changed in the Character's view, with "Level Up…".

### Checked

- iPhone simulator, with a package made by the real import of the book (model off): the steps list and editors, "New Character from Rule…" to level 3, "Level Up…" to level 4, level and height in the Character view.
- Not tried: "New Rule from PDF" through the app's own screens (the simulator's file picker takes no synthetic taps), "Read the Rule" with a real model, the Adventure generator and Solo Game screens, iPad, Mac and Vision Pro windows.
- A run at level 30 takes about 2.5 seconds in the simulator, so each change on the screen waits that long there.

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
