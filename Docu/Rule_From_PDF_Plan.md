# New Rule from PDF

Status: built 2026-12-23 (see "As built" at the end). This is the **first** piece of the Character Generator (`Docu/Character_Generator_Plan.md`).

## Request

1. A menu entry in the Rule list, like the other modules have.
2. The same steps as "New Adventure from PDF".
3. Give as much of the book as possible to the Table extraction.
4. Then find rules in it, such as Character creation and level-up.

Principle from the generator plan: rules say what to do and **link** to Tables and imported Rules; they repeat neither lists nor formulas.

## What to copy (under `Modules/`)

| Piece | Where |
|---|---|
| Menu entry | `NewItemSourceAction`; `TableRPG/View/TableFromPdfPresentationModifier.swift`, attached in `TableRPG/Root/TableRootView.swift` |
| Flow, progress, review | `AdventureRPG/Model/AdventurePdfImportModel.swift`, `View/AdventurePdfImportFlowView.swift`, `View/AdventurePdfExtractionView.swift` |
| Reading the PDF | `PdfRPG/Pdf/PdfAdventureSource.swift` (`adventureContent`: text, classification, pictures, tables) |
| Tables | `TablePdfImport.readAll`, saved by `TableRootModel.importPdfTables` |
| Describe what was made | `ImportedSummaryExtractor` |

`RuleRPG` imports only `CoreRPG` today. It needs `PdfRPG`, `GeneratorRPG` and `TableRPG` (a project change; no cycle, since none of them imports `RuleRPG`).

## Test book

`Resources/RPGResourcesDebug/Resources/TestPdfs/Dungeonslayers 4.pdf` (Git LFS, 172 pages; printed page = PDF page − 10).

- Character creation: PDF pages 11–16. Expected tables and steps are in the generator plan.
- Armor by class: page 51. Price lists: around pages 88–90.
- Level-up pages: not located yet.
- Table extraction was already measured on this book (about 130 spells, 128 talents, equipment and potion lists).

Big-fixture tests belong in the `PdfExtractionTests` target (not on CI). `pdftoppm` is not installed: render pages with a small PDFKit script.

## Decisions (2026-12-23)

- **Rules made:** only creation (`character-creation`) and level-up (`level-up`), one entry per step, in a folder named like the PDF. Spells, talents and price lists stay Tables.
- **Finding:** code locates the chapters (PDF outline and headings); Private Cloud Compute (OS 27) writes the steps with links to the Tables. Without PCC a chapter is saved as plain text.
- **Review:** full review like "New Adventure from PDF": marked areas on the pages, editing of each step and table.
- **Characters:** changed later the same day: the import also runs the "Monsters & NPCs from PDF" extraction, with an optional template Character (at first: none).

## As built (2026-12-23)

| Piece | Where |
|---|---|
| Menu entry, flow, progress, review | `RuleRPG/View/RuleFromPdfPresentationModifier.swift`, `RulePdfImportFlowView.swift`, `RulePdfExtractionView.swift`, `RulePdfReviewView.swift`, `Model/RulePdfImportModel.swift`, `RulePdfReviewModel.swift` |
| Saving | `RuleRPG/Root/RuleRootModel+PdfImport.swift` (Tables by `TableRootModel.importPdfTables`) |
| Reading | `PdfRPG/Pdf/PdfRuleSource.swift` |
| Chapters (code) and steps (PCC, or plain text) | `GeneratorRPG/BasicAI/RulePdfImport/` |
| Review pieces shared with the Adventure import | `PdfRPG/View/PdfReviewViews.swift`, `PdfRPG/Model/PdfReviewState.swift` |

- Vision runs on the whole book only when the text layer gives no chapter (about 1.5 minutes instead of more than 10 on the test book). Table pages still use it, as in "New Table from PDF".
- PCC can refuse an answer that repeats the book ("Recitation detected"). The instructions ask for own words, and a refused chapter is tried once more in keywords. If that fails, the chapter is saved as text.
- Monsters are added in a second step (2026-12-29). First the Tables, the Rules and the blueprint Character of the creation Rule are saved; the screen then shows the blueprint's editor with "Add Monsters" and "Skip Monsters" (`RulePdfBlueprintView`). Each monster is a copy of the blueprint with the stat block's values written over it, a formula too; values the blueprint lacks are added, entries the stat block does not name stay as in the blueprint (`CharacterRPG/Controller/CharacterBlueprintMonster.swift`). Stat block names are matched to the blueprint over the whole book: the same name, else an abbreviation of a number entry, longest first (`GEI` takes `Geist`, so `GE` is `Geschick`). The template Character picker of the start screen is gone.
- A book without a creation chapter, or a Rule without steps, has no blueprint: its stat blocks become Characters as "New Monsters & NPCs from PDF" makes them, with no pause. Portraits become Photos either way. The test book gives 96 stat blocks from the text layer, 3 without a name, a few false ones ("Auto", "4. Tunnel", the example creature). Vision runs on the whole book only when there is no chapter or most creatures have no name.
- The user picks the model (On Device or Private Cloud Compute, as in the generators; no silent switch). PCC is offered first. The on-device model gets the chapter in pieces of 3,000 letters, halved when still too long; a piece it fails on stays as book text. Its steps are rougher (in the test run 10 creation steps, some muddled or copied from the book).
- A step can only link a Table on the chapter's pages, or one its text names.
- PCC does not work in a test runner (no entitlement, fatal error): try the writer in the app.
- Checked in the iPhone simulator with the test book: 102 Tables, both chapters written by PCC, step selection marks the page, Discard removes all. Not tried: Done, iPad, the Mac and Vision Pro windows.

### Reusing what the library has (all PDF imports)

- A switch on the screen an import starts from (on by default, one setting for all imports): a Table, Character, Map, Photo, Rule or Adventure with the same name and content is not made again. Code: `CoreRPG/Import/ImportReuse.swift` (`ImportMatcher`), `PdfRPG/View/PdfImportReuseViews.swift`.
- Same name, other content: the entries it lacks (by name) are added; entries of the same name keep the library's text. Only when both share at least one entry name and are of one kind (die of a table, picture of a map), and never for a made-up name ("Table on page 5").
- What the library had is not filed into the import's folder, not described again and never deleted by the review; Discard takes out only what was added.
- A Rule's steps are written anew by the model on each import, so a second import adds the steps whose titles are worded differently. Measured with two imports of the test book (names compared by hand): 5 of 9 level-up steps and 1 of 10 creation steps had another title and would be appended as near duplicates. Open: whether a Rule should be reused as it is instead of merged.

The Rule import also has a switch "Describe What Is Made".

### One system per folder (2027-01-01)

- A book is one game system. Its Rules, also a single one, go into a Rules folder named like the PDF. Only the Rules in that folder are reused or updated (chapter Rules and list Rules); a Rule of the same name elsewhere is left alone.
- The blueprint goes into a Characters folder named like the Rule's folder (or like the Rule without one), and the monsters copied from it join it. A blueprint loose at the top level is filed on the next import.
- Level-up Rules are offered by folder: character generator, "Level Up" and adventure generator only list those in the folder of the creation Rule.
- A monster of the Rule import is only reused from the blueprint's folder: a copy of another system's blueprint is another monster.
- Still library-wide: Tables and Photos.

### Open

- The attribute minimum of 4 (page 11) is outside the creation chapter and missing from the steps.
- Steps are readable sentences. The Character generator will need a line form it can run (`pick 1 from …`).
- Tables with the same name ("Volk", "Volk 2") are told apart only by their number.
- Discard leaves the Dice items made for dice tables, as the Adventure import does.
