# Character Generator

Status: 2026-12-23. A first version for player characters at level 1 is built ("New Character from Rule…"). The sections after "As built" are the earlier design notes; where they differ, "As built" counts.

## As built

"New Character from Rule…" is in the "+…" choices of the Character list. It runs on a Rule tagged `character-creation`, the one "New Rule from PDF" makes.

Decided: player characters at level 1; generate the whole Character, then adjust; the model reads the Rule once and you check; the blueprint is built from the book.

1. **Read the Rule** (once, Private Cloud Compute or on device): the model turns the steps into action lines that start with ⚙ and are stored in the Rule. Reading again replaces them, except the blueprint line.
2. **Generate:** code only. Each choice can be rolled again, changed or locked.
3. **Create:** a blueprint Character is made once from the value names and formulas; every Character is a duplicate of it, so its formulas point to its own entries. The blueprint is the template (see below).

Action lines: `pick X from [Table]`, `choose [n] X from a; b`, `spread N on A, B (min-max)`, `add N to A, B`, `set X = v`, `formula X = expression`, `blueprint [link]`, each optionally with `if Name = Value`.

What code puts right in the model's lines (`CharacterRuleCleanup`, `CharacterRuleSheet`):
- Bonuses per race and class are written from the rows of their Tables.
- A choice that only repeats such a bonus is dropped.
- A spread loses the names that belong to a smaller spread.
- The short forms in formulas (KÖR, HÄ, GEI) stand for the full names.

### DS4: what to check after reading

Seen in real runs; the model's lines differ from run to run.
- The attribute minimum of 4 is missing (it is outside the chapter): change `(0-8)` to `(4-8)`.
- No spell and no equipment lines: the Rule's steps do not name them in a form the model uses.
- The classes may come as Krieger, Späher, Heiler, Zauberer, Schwarzmagier instead of three classes.
- Talents may be one long list without class conditions.
- Item and talent effects (robe: Aura +1) are not applied.

### Not built

Level-up, starter packs, spells with their values, statistics from example Characters, class and race modules.

### The blueprint is the template (2026-12-25)

The separate template Character of both generators is gone.

- **Edit Blueprint** in a creation Rule makes the blueprint if the Rule has none (`blueprintCharacter(ofRule:)`) and opens it. The generator still makes it on first use.
- **Structure:** entries, groups, formulas and dice of the blueprint are what a new Character has. What the Rule calculates or names and the blueprint lacks is added.
- **Values:** what the Rule leaves alone keeps the blueprint's value. Bonuses and bought points come on top of it, and conditions see it; a choice, a taken entry or a point spread replaces it.
- **Adventure generator:** monsters and animals are copies of the blueprint of the chosen creation Rule, with its values.
- PDF imports keep their own reference Character: it reads stat blocks and has no Rule.

### Models and "No AI" (2026-12-25)

- **Writer:** "No AI", on device or Private Cloud Compute. A model runs on open and on Roll All. With a concept it picks the choices; without one the dice do.
- **Points:** code weights them toward the values a class or race bonus names (`CharacterRuleRun+Balance`); bonuses that can go to more than three values are ignored.
- **Story:** name, tags and background story are written last, from the choices made. Both models write them. Answers are plain "Name: value" lines under the permissive guardrails: guided generation refused ordinary concepts and gave unreadable choice names.
- **No AI:** random values and a name from `CharacterFantasyNames`.
- **Checks:** `CharacterGeneratorDS4Tests` (no model, always runs) and `CharacterGeneratorEvaluationTests` (on device, `TEST_RUNNER_CHARACTER_GENERATOR_EVAL=1`), both in `AdventureRPGTests` on `DS4-CharacterCreation.gmz`.

## Goal

Generate a playable Character from the library, mostly with seeded algorithms. AI only writes the name, the backstory and the tags, with an offline fallback (the split the Map Generator uses).

## Important: formulas are handled by Character duplication

A calculated entry (Spellcasting = Mind + Aura) is a value link to entries of a Character. A generated Character must point to its **own** entries, not to those of the blueprint.

**The generator does not need its own logic for this. Build on the duplication of Characters.**

- `EditController.duplicate(itemId:withCopy:)` (`EditController+Duplication.swift`) copies the Character and its group sub-Characters and fills a map of old id → new id.
- `LinkController.repairDuplicateLinks(models:mapper:)` then re-points every value link in the entry names and values. Entries are matched by their **position**, not by their name.

Conditions for this to work:

1. **Base and class modules are copied in one run, with one merged map.** A link to a Character that is not in the map stays as it is and keeps pointing to the blueprint. So a formula in the Wizard module that points to "Mind" in the base is only re-pointed when both are in the map. Duplication follows group entries only; a module chosen by a table roll must be added to the run by the generator.
2. **Entries keep their position.** Each module stays its own group. New entries are appended, never inserted, and nothing is reordered before the links are repaired.
3. **Base formulas refer to base entries only.** A formula in the base that points into a module has no target when that module is not chosen.

## Different classes have different entries

Decide the class first, assemble the entry list, then fill in values.

```
Base:     Name, Race, Class, Body, Agility, Mind, Hit points
Warrior:  group "Combat talents"
Wizard:   Mana, group "Spells" (3 entries, each linked to the Spell table)
```

- A module is a small Character with only what a class (or race) adds.
- The text of a class table entry links to its module. The table engine follows table links only today; following a Character link is new. No data model change.
- Number of spells = number of spell entries in the module, rolled without repeats.
- Spells by level = separate tables per level range.
- A module entry with the same name as a base entry: `+1` adds, a plain number replaces.
- First version: one complete blueprint per class in a folder. Modules come later.

## How an entry gets its value

| Entry in the blueprint | Value |
|---|---|
| Formula | Recalculates (see above) |
| Links to a table | Seeded roll on the table, linked subtables included |
| Number without a formula | Learned from example Characters, or a point budget |
| Selection | How often the examples have it |
| Name | Name table, or built from the examples' names |
| Anything else | The blueprint's value |

## Algorithms

- **Examples folder:** per entry the range and median, per attribute group the total.
- **Point budget:** the group total spread by the class's typical weights, within the observed limits.
- **Conditioning:** race and class are rolled first; statistics come from matching examples, from all when too few match.
- **Level scaling:** growth per level, fitted for each number.
- **Seed and locks:** keep what you like, reroll the rest (`MapGeneratorRandom`, to be moved to `CoreRPG`).
- **Check:** calculate the formulas, reroll results outside the observed range.

## Traps

- An entry's dice (`diceId`) are rolled during play. They are kept, never rolled for the value.
- Numbers are stored as `base|current`. The current part is reset, or damage and modifiers come along.
- `duplicate()` saves at once. A preview needs an unsaved copy; nothing is saved on Cancel.

## Order

1. Blueprint per class, table rolls and formulas, with preview, locks and reroll.
2. Statistics from an examples folder.
3. Class and race modules.
4. Level and danger scaling, then values for the Adventure Generator's creatures. They have none today by decision, so this changes that decision.

## What the Rule module stores (checked 2026-12-23)

Checked in the code and in the pack files of `ds4.zip`. No import was run to look at the stored rules.

- One `RuleModel` per spell, talent or item. Flat entries with `kind` and `parentId` form a tree.
- A Foundry import keeps all `system` values as `.value` entries, for example group `minimumLevels` → `wizard` = `4`.
- `sourcePayload` keeps the original JSON; `sourceMetadata.subtype` says spell, talent, weapon and so on.
- Imported text cannot hold links (they are escaped). Hand-written entries can link to tables and Characters.

| DS4 data | Use for the generator |
|---|---|
| 132 spells with a minimum level per class (healer 80, wizard 108, sorcerer 104) | Spell choice by class and level, usable as it is |
| 123 talents with a maximum rank | Rank limit only; class and level requirements are not data (10 descriptions name a class or level) |
| 325 weapons, armor, shields, equipment, loot | Starting gear |
| 26 racial abilities | No field names the race |

**Not in the data:** races, classes, the creation procedure, point budgets, the experience table, points per level.

## Creation and level-up rules

The two approaches belong together: Private Cloud Compute drafts the rules **once**, the game master corrects them, and generation then runs as an algorithm.

- Not per Character: a whole rulebook does not fit in the 32K context, PCC has a daily limit, needs a network and OS 27, and a model is weak at point arithmetic and limits.
- Input: the creation and level-up chapters only. Class and experience tables can come from "Table from PDF".
- Storage: a Rule tagged `character-creation` or `level-up`, one entry per step, kind `.text`, the step as a readable line. No Core Data change. A new `RuleEntryKind` case would make older app versions fail to decode the Rule.
- Step kinds: roll on a table, spread points, choose from rules (subtype, class, level), add a module, set a formula.
- A rule choice reads the entries, not `sourcePayload`, so corrections and hand-made rules count.

## Level up

- The Character links to the rule it was made with; level-up reads that link.
- Level-up runs the steps for the new level on the existing Character: it adds points, ranks and spells and never rerolls.
- A review sheet shows the changes and asks for the choices before anything is saved.
- Only the base part of `base|current` changes.

## DS4: rules for a first Character

Source: `Resources/RPGResourcesDebug/Resources/TestPdfs/Dungeonslayers 4.pdf`, PDF pages 11–16 (printed 1–6; printed page references are 10 less than PDF pages).

**Principle: a rule says what to do and links to where the choices are. It repeats neither lists nor formulas.**

| Content | Lives in |
|---|---|
| Procedure, point budgets, limits, conditions | the creation Rule |
| Choices (race, class, talents, basic kit, starter packs) | Tables; entries link to Rules |
| Spells, talents, items, racial abilities and their effects | the imported Rules |
| Combat value formulas | the blueprint Character (value links) |

### Tables to extract

| Table | Entries | Each entry holds |
|---|---|---|
| Volk | Elf, Mensch, Zwerg | ability links, bonus choices, extra talent points |
| Klasse | Krieger, Späher, Zauberwirker | bonus choices; Zauberwirker links the next table |
| Zauberwirker-Art | Heiler, Zauberer, Schwarzmagier | |
| Talente Stufe 1 (6 tables) | Alle, Krieger, Späher, Zauberwirker, Heiler, Schwarzmagier | a link to the talent Rule |
| Grundausrüstung (type "all") | basic kit | a link to the item Rule |
| Startpakete (4 tables) | Krieger, Späher, Heiler, Zauberer & Schwarzmagier | links to the item Rules |
| Name, Geschlecht | not in these pages | |

No spell tables: the spell Rules' `minimumLevels` give the list.

### Steps

| # | Book step | Line |
|---|---|---|
| 1 | Volk | `pick 1 from [Volk]` |
| 2 | Klasse | `pick 1 from [Klasse]` |
| 3 | Attribute | `spread 20 on Körper, Agilität, Geist, 4–8` |
| 4 | Eigenschaften | `spread 8 on ST, HÄ, BE, GE, VE, AU, 0–4` |
| 5 | Boni | `add 1 to one of Volk bonus; add 1 to one of Klasse bonus` |
| 6 | Erster Zauber | `if Klasse = Zauberwirker: pick 1 spell of Art, level 1` |
| 7 | Ausrüstung | `take all [Grundausrüstung]; pick 1 from [Startpaket of the class]; keep the rest of 10 GM` |
| 8 | Kampfwerte | nothing to do: blueprint formulas |
| 9 | Talent | `TP +1; spend TP on [Talente Alle] and the class's table` |
| 10 | Letzte Schliffe | `level 1, EP 0, LP 0; 1 language; if GEI 6+: scripts; name, gender` |

Verbs: pick, spread, add, take, set, with `if` conditions. Free text (background) is for the game master or AI.

### Cross-check with the DS4 data

- Level 1 spells: the data has all of the book's. It has two more healer spells (Duftnote, Wolke der Reue), and "Magie entdecken/identifizieren" is two spells.
- Talents: 34 of 36 by name. "Wissensgebiet" is spelled "Wissensegebiet"; "Umdenken" is missing.
- Racial abilities: all 6. Basic kit: "einfache Kleidung" and "Tragetasche" were not found.
- Effects are data (Robe: Aura +1; Kampfstab: Zielzauber +1; Zäh: Abwehr +1; Einstecker: LK +3). 36 of 123 talents have them. They need a map from the effect path to the entry name.

### Limits the formulas need

- Armor lowers Zaubern and Zielzauber **except cloth** (PDF page 12 only, not in the formula box on page 15). The blueprint needs a separate armor value for spells.
- The attribute minimum of 4 is on page 11 only; the creation step on page 14 names just the maximum.

### Test case

The book's elf wizard: Körper 6, Agilität 6, Geist 8; Härte 2, Geschick 3+1, Verstand 1, Aura 2+1; Feuerstrahl; runed robe and Kampfstab. The generator given these choices must get LK 18, Abwehr 8, Initiative 6, Laufen 4, Schlagen 7, Schießen 10, Zaubern 12, Zielzauber 13, Feuerstrahl 14. (The book shows Zielzauber 14 because it adds the spell bonus there.)

### Spell values (decided)

The spell bonus counts for its spell only. Zaubern and Zielzauber are shown without it, and each spell is its own number entry with a value link:

- `spellType` spellcasting (96 spells): `[Zaubern] + bonus`
- `spellType` targetedSpellcasting (36 spells): `[Zielzauber] + bonus`
- The bonus is `spellModifier.numerical`. 40 spells also have a part that depends on the target (for example `-(KÖR+AU)/2`); it cannot be calculated and stays in the spell Rule.
- The entry's name links to the spell Rule. A spell learned at level-up gets the same kind of entry.

### Starter packs (decided)

Written by us, not from the book. Prices and limits are from the book's price list (PDF page 90) and armor table (PDF page 51).

| Class | Pack | Contents | GM | Rest |
|---|---|---|---|---|
| Krieger | Schwert und Schild | Langschwert, Holzschild | 8 | 2 |
| Krieger | Schwere Waffe | Streithammer (2h), Lederpanzer | 10 | 0 |
| Späher | Bogenschütze | Kurzbogen (2h), Lederpanzer | 10 | 0 |
| Späher | Schleicher | Dolch, Schleuder, Lederpanzer, Dietrich, Seil | 8.1 | 1.9 |
| Heiler | Feldheiler | Lederpanzer, Speer | 5 | 5 |
| Heiler, Zauberer, Schwarzmagier | Gelehrte (the book example) | Robe (runenbestickt), Kampfstab (2h) | 8.5 | 1.5 |
| Zauberer, Schwarzmagier | Sparsam | Robe, Dolch | 3 | 7 |

Limits any pack must keep:

- Armor by class: Krieger all; Späher no plate armor; Heiler cloth and leather; Zauberer and Schwarzmagier cloth only. Shields are free for all, but not with a two-handed (2h) weapon.
- Dwarves cannot use Bihänder, Schlachtbeil, Langbogen or Elfenbogen.
- Worth a table of its own ("Rüstungen nach Klasse") for level-up and manual changes.
- The data has no "2h" mark and no class limits; both come from the book.

### Open

- Laufen is AGI/2+1; these pages do not say how to round odd values (number entries truncate).

## Open decisions

- Creatures and NPCs as well, later? The first version makes player characters only.
- An examples folder for statistics, in addition to the blueprint?
