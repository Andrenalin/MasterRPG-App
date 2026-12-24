# Opening maps from a map: villages, areas, houses and neighbouring landscapes

## Decisions (user, 2026-12-24)

- Double tap: a hidden hex or room is shown, as before. A shown village, area or numbered building opens a dialog:
  Open Map or Create Map…, and Hide from Players. It works on the 2D map and on the 3D table, visionOS included.
- A hex of a region landscape opens a battlefield map of a typical spot in it: the same kind of land, its river or
  road running the same way.
- A landscape goes on in separate maps that share a strip 2 hexes wide. With a player pin within 2 hexes of an edge
  the game master is offered to continue there; it can also be picked at any time. Player pins move to the matching
  spot, other pins stay.
- Only the numbered buildings of a village or city open. The story of the building shapes its rooms.
- The wizard's answers are stored on the map.
- Only the game master opens or creates maps. tvOS opens existing maps and has no wizard.

## Design

- `MapGeneratorRecord` (Core Data `generatorData`, optional, added to the existing model version): the wizard's
  settings, the map it was opened from, and for landscapes the world it belongs to and its rivers and roads. No
  story text. Never sent to players.
- A child map's id is derived from the parent's id and the spot (`MapDrilldownId`), so nothing is written on the
  parent: map content is not saved while a game runs.
- A village or hex in the shared strip of two landscapes keeps one id on both.

## Steps

1. [x] Record, Core Data field, merge, copy, wire format
2. [x] The three wizards store their answers
3. [x] Targets, child ids, the dialog on the 2D map; village and house wizards prefilled
4. [x] 3D table and visionOS
5. [x] Area maps
6. [x] Neighbouring maps, the edge prompt, moving the player pins
7. [x] Strings (de, th), tests, builds, simulator

## Verified on the iPad simulator

The dialog in the editor and in a game, creating a village and a manor, going back, the next map to the east (its
shared strip matched), the area wizard's preview.

## Not verified

- The offer at an edge with a player pin near it, and the pins moving to the next map.
- Double tap on the 3D table and on visionOS; macOS and visionOS editor windows switching maps; a player on a real
  device.
- Creating an area map from its wizard (covered by a test).

## Limits

- The map editor's own 3D preview only shows and hides.
- A landscape made before this has no record: its neighbours take its heights in the shared strip, not its rivers and
  roads.

## To do before a release

- Deploy `generatorData` to the CloudKit production schema.
