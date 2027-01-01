# Rule lists (talents, spells)

Status 2026-12-29: all five phases built on `develop`, not committed. The example was run in the iOS simulator. Builds on `Rules_Characters_Plan.md`.

Where the build differs from the text below:

- A `write` step runs after the other sub-steps of its pick, wherever it stands. The editor creates it when the list is added, so a rank step added later stands after it.
- A requirement with an empty value name applies to everybody; its level and highest rank still count.
- "Fill from Table…" asks, for each short class name of the Table, both the name of the value and what it says there.
- The Write editor has one field for the line of the entry; left empty it writes the rank.

## Why

Who may take a talent is read today from the first line of a Table entry (`KRI 4 (III), SPÄ 1 (III)`), and the class from a value with one of a few fixed names. That is the way one book writes it. Other systems need their own requirements, their own values and their own way of writing them on the Character.

## Decisions (user)

- A list is a **Rule**: "Talente", "Zauber". One Rule section per talent or spell, with a link to its Table entry.
- A section says who may take it, in blocks, and holds any other values (`ZB`, `Preis`, `Distanz`, …).
- The **level-up Rule's steps decide what is written**: choose from the list, rank +1, write into a group.
- A Character entry has one name (a link) and one value.
- `Preis` is only shown.

## Example

```
Rule "Talente"
  Akrobat
    Klasse = Krieger     Level 4   Rank 3
    Klasse = Späher      Level 1   Rank 3
    Text: [Akrobat](Table entry)

Rule "Zauber"
  Allheilung
    Klasse = Heiler      Level 10
    Text: [Allheilung](Table entry)
          ZB: 0
          Preis: 650
          Distanz: Berühren
          Abklingzeit: 24 Stunden
          Zaubertyp: Zauber

Level-up Rule
  Bonus            +1 Talentpunkte
  Choice           from Talente, one for each point of Talentpunkte
    Bonus          +1 {entry}
    Write          into group Talent: {entry}, value = rank
  Choice           from Zauber, 1
    Write          into group Zauber: {entry}, value = ZB
```

## Data

No new Core Data or CloudKit field. Everything goes into `RuleStep` (JSON in `CD_step`, which still has to be deployed to production if that is not done).

- New kind `listEntry`: `requirements: [{ name, value, level, rank }]`.
- New kind `write`: `name` is the group, `expression` is the name of a line of the entry; empty means the rank.
- A `choice` takes a list the way it takes a Table: `tables` holds a link to the list Rule.
- Other values are lines `Name: Value` in the section's text. Expanding the Character's link shows that text, with the Table link in it.

An older build keeps a step of a kind it does not know, untouched.

## Reading a list

- A block matches when the Character's value `name` has `value` among its parts (case ignored) and the level reached is at least `level`.
- Several blocks: any one is enough. The highest `rank` of those that match counts.
- No block: everybody may take it. A missing level or rank is 1.
- Nothing matches: not offered. No guessing from short forms, and no "offered everything" for an unknown class.

## Level-up run

- **Known already:** the Character has an entry of that name. Its rank is the number when the Choice's `write` step writes the rank, else 1. So a spell with `ZB = 0` still counts as known.
- **Offered:** a block matches and the rank is below the highest rank.
- **Sub-steps run once for each pick.** Today they run once for each name, so two points on one talent would cost two and raise it by one.
- A list `choice` writes nothing itself; its sub-steps do.
- A `write` updates the entry of that name, else adds it to the group. Without such a group it goes on the Character, as today.
- A new entry is added even when its value is `0` or empty. Today those are left out, in "Level Up" and in the generator.
- The entry's name links to the section of the list Rule.

The same steps work in a creation Rule.

## Editors

- **Step "List Entry":** blocks with value name, value, level and rank. The Rule section shows them in one line; a tap opens the editor, as for other steps.
- **Choice:** "Add List" beside "Add Table", with the Rules that have list entries. The first list added to a Choice without sub-steps creates its `write` step.
- **Step "Write":** the group, and "Rank" or "A line of the entry".
- **"Fill from Table…"** in a list Rule: one section for each row, with the Table link. Where the row has the old first line, its blocks are filled in; its classes are matched to full names that the user confirms. Without this, a talent list means typing a hundred sections.

## Phases

1. `RuleStep` kinds and fields, coding, summaries. Tests: round trip, older steps encode as before.
2. Engine: list rows, matching, known entries, one sub-step run per pick, `write`. Tests with the example above.
3. Saving: "Level Up" and the generator write the entries, the links and the `0` values. The provider hands over list Rules.
4. Editors, German and Thai strings.
5. "Fill from Table…".

Each phase: build all platforms, run the CharacterRPG and RuleRPG tests. After phase 4, try the example in the simulator.

## Unchanged

Tables with the first-line format and the switch "Each entry is a value with its rank" keep working. Lists are a second way, not a replacement, and nothing is migrated.

## Not included

- "New Rule from PDF" and "Read the Rule" do not make lists.
- `Preis` does not take gold.
- One requirement block cannot combine two values ("Elf **and** Strength 13").
- A talent with the same name as another value of the Character would share it, as today.

## To check while building

- A link to a Rule section opens and expands from a Character entry.
- Export, import and link repair carry the list Rule along with the level-up Rule.

## New Rules from Tables (added 2026-12-29)

User decisions: a "New Rules from Tables…" choice in the Rule list's "+" menu, one list Rule per ticked Table; values are
read exactly as written and reviewed before anything is added; the circles beside spell headings are read from the PDF.

- **Values** (`CharacterRuleRowValues`): a line counts when it starts with `Name:` (or `Name =`), or with the short codes
  of unnamed cells ("D, Preis: 2SM"). The review lists every name with its count; it can be switched off or renamed, and
  the codes are kept once they get a name. Long texts ("Effekt:") start switched off and stay in the Table row. No Apple
  Intelligence is involved, so it works on every device.
- **Rules**: one per Table, named like it. A list of that name gets only the entries it does not have yet. "Fill from
  Table…" shows the same review.
- **Spell levels** (`TablePdfMark`): the Table reader keeps the number and colour of each circle and writes them as the
  first line of the entry ("Weiß 10, Grau 8"). The review asks which class each colour means. A spell Table imported
  before this has no such line and must be imported from the PDF again.

Run in the iOS simulator on the rulebook's spell pages: import as Table, then New Rules from Tables: classes Weiß, Grau,
Schwarz; values Preis, ZB, Dauer, Distanz, Abklingzeit on; the Rule's entry "Allheilung" has the link, the values and
"Class = Weiß, level 10".

## List Rules in "New Rule from PDF" (added 2026-12-29)

User decisions: an own step before saving, with the class and value review right there.

- After the book is read and before anything is written or saved, the import pauses on its Tables ("Continue" goes on,
  Cancel saves nothing). A book without Tables is not asked.
- **Proposed** (`CharacterRuleListSuggestion`): a list (no die) of at least 8 rows, half of them with requirements or
  values, that the chapters on creation and level-up name at least twice, or whose short value name ("WB", "PA") they
  use. Not one named like a formula value ("Laufen"), and of two Tables of one name only the first.
- On "Dungeonslayers 4": Talentbeschreibungen, Liste der Zaubersprüche, Rüstungen, Waffen.
- Each ticked Table becomes a list Rule in the folder of the import, shown and discarded in its review. With "Make
  Tables" off the ticked ones are made all the same. With "Reuse Existing Items" a list of that name gets the new
  entries, and a list made from a reused Table of the library has all of that Table's rows.

## Character entries from the lists (2027-01-01)

The derived creation and level-up steps linked the raw Tables, so the list Rules and their conditions were never used,
weapons and armor had no step, and entries had no groups.

User decisions:

- A filled character sheet PDF is read for hints (group titles, columns, base values): optionally in the list step of
  "New Rule from PDF", and with "Apply Character Sheet…" on an existing Rule.
- A spell or weapon entry is calculated (link to Zaubern / Schießen plus ZB / WB) and has a D20.
- Creation buys one weapon and one armor with the start money.
- What cannot be read is proposed and confirmed before saving.

Data (all in `RuleStep`, no new Core Data field):

- `write`: `expression` may be a calculation. `{Probe}` is the value the entry's line "Probe" names; a name that is a
  line of the entry is that line's number; every other name is a value of the Character. `dice` is the die.
- `choice`: `paidFrom` names the money value, `priceLine` the line of the entry that holds its price. Only what the money
  covers is offered; the price is taken from it, rounded up to whole coins of the money value.
- Groups: a `write` step names the group. Creation and the blueprint create it; level-up creates it on a Character that
  lacks it (before 2027-01-01 the entry then went on the Character itself).
- Class conditions of a list are matched by value name and full value, so "ZAW" and "Heiler" are mapped to the choice of
  the Rules that offers them ("Klasse = Zauberwirker", "Zauberschule = Heiler"), in the import review and on apply.

Limits: talents and spells are rewired only where a step already chooses them. The on-device model can leave chapters
incomplete, which leaves no such step. Without a start money step, weapons and armor are chosen unpaid.
