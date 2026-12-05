# Change Log

<<<<<<< Updated upstream
## 3.2 (build 642) — changes since 3.1
=======
## 3.2 (build 659) — changes since 3.1
>>>>>>> Stashed changes

35 commits, from tag `fbe17fee4` to `c1522e2a2`.
154 commits, from tag `3.1.0` to `fbe17fee4`.

### New features
- **Animated maps**: a Photo can be an mp4 video, and a map that uses it plays the video muted and in a loop, in the 2D map editor and on the 3D table. Imported videos are converted to a small silent mp4 so they fit in one game message.
- **Game layout**
  - Drag handles resize the game sidebar panels. Double tap a handle to reset the panel. Sizes are saved per layout.
  - The sidebar is replaced by layout options for the game master.
  - A bottom layout with two columns on iPad, and a new menu layout on iPhone.
  - Player selection and the log / players view open as windows.
  - A character is selected by default in the player selection.
- **Inspector** for stack-based devices like the iPhone Duo.
- **Dice**: the character dice row remembers the last round and result for each dice value.
- **Files**: download all files from iCloud, and replace a file's URL, in the file module.
- **Ask AI**
  - The prompt ends with the language of the request, so a German request on an English adventure gets a German answer.
  - Generated entries are cleaned in code, and existing entries are listed with their first sentence.
  - New evaluation tests, fixtures and a report. The strict pass rate went from 43% to about 83%. The 95% goal was not reached (`Docu/ASK_AI_EVAL_REPORT.md`).
- **3D table and visionOS**
  - The 3D table is the default on visionOS. All controls sit on the table in panels, and the game starts without the 2D window.
  - Character and monster standees for pins on all platforms except tvOS. Pins face the camera, and the table is bigger.
  - Pins can be shown or hidden, and stand colours changed.
  - Room highlight in 3D. On 2D, a room turns red when a visionOS player looks at it.
  - The map is rotated on the 3D table.
  - d3–d20 dice in the 2D image-dice colours, with a new colour technique and bevelled edges. Dice tab on visionOS.
  - The new player controls in visionOS games.
  - Audio player volume and scrub bar work on visionOS.
- **Battle rounds**
  - Mark and remove opponents.
  - A dead attacker's card collapses to photo, name and Mark Alive.
  - Option to hide hidden pins.
  - Settings slide over in the battle round view.
- **Game**
  - Sound effects as a second audio track during the game.
  - All modules allow edits during the game.
  - Tables generate as the default game action, so the game master can quickly generate items with the players.
  - New game master layouts that show more at once, and a bottom/trailing layout for iPhone players.
  - Adventure and character game windows have AI and quick-entry buttons.
  - Weather lightning is sent by the game master to the players.
  - File size byte count for the game master.
  - Pins behave like player pins in 2D and 3D.
- **AI (Foundation Models)**
  - Extract information from PDFs, characters, maps, adventures and photos, from the list and as a batch.
  - Map and character generator from a photo, as a menu action.
  - Tag suggestions.
  - A banner when a photo's description or tags are empty and cannot be used for extraction.
  - Evaluation suites and test plan: PDF tags 93%, tables 97%, maps 93%, adventures 96%, characters 98%.
- **Lists and selection**
  - Keyboard shortcuts for selection mode, drag to select, and Shift-Up/Down.
  - Select all / none from the folder context menu.
  - System menu commands and shortcuts for Select All and Delete.
- **Search**: by level for adventures and monsters.

### Changes
- Character heights are normalized for pins on the map and the 3D table.
- The 2D/3D icon for the map.
- Resize handles look like the map resize handle.

### Fixes
- **Sync**: the history cleanup no longer deletes the CloudKit mirroring token. Before, a device that did not write for 7 days could get error 134301 and re-import from CloudKit. The cleanup now runs only on the local store.
- **Maps**: the character link of a map pin is registered.
- **Game**
  - Many small fixes for the new slider-style layout.
  - More padding for the game toolbar on all devices.
  - The inspector width.
- **Tests**: flaky audio tests.
- **Dice**
  - A player's dice stayed at the old seat, and guests had no result popover.
  - Master dice name, dice sound and dice texture loading.
- **visionOS**
  - Player table turned twice with another Vision Pro, and table rotation.
  - Hover effect, only one photo and weather 3D view, audio and dice overlays in detail views.
  - A possible background crash.
  - The 3D pin action menu, weather lightning, battle window size, character pin selection on the 3D map, and photo pins.
- **Game**
  - Files are downloaded before they are sent to players.
  - Join removed for proxies and observers.
  - Apple TV works again.
  - All game windows close after the game.
  - Audio observation, player volume, the second main window on close, and the connection-lost panel.
  - Quick dice position for iPhone players.
  - The adventure and character game view keeps its UI state.
- **Data and folders**
  - Folders with the same name, sync without a folder, and imports when groups were deleted in a newer version. Stale groups are cleaned up on validation.
  - Edit saves are applied.
  - Thumbnail cache limits by count, not only cost.
  - Opening a folder was slow.
- **UI**
  - A possible crash in the keyboard toolbar.
  - Return adds a new line in the macOS Quick Editor.
  - German translations and two-line error messages.
  - The AI button is hidden while the item header or entry view is shown.
  - The statistics character chart keeps its grid lines.

### Audits and hardening
- Code audits 25–31 and the testing-gaps audit, fixed with tests.

### Build, test and housekeeping
- Version bumped to 3.2 (build 642).
- The project file is now in the JSON format.
- Snapshot tests with references, stored through Git LFS.
- Release archive build and CI fixes.
- New skills (code audit, ship) and a cleaned-up CLAUDE.md.
-  Game screen snapshots show the layout options menu and the wider toolbar. Four snapshot references are stored in LFS.
- The `build-verify` skill runs on Haiku.
## 3.1 (build 631) — changes since 3.0.1

123 commits, from tag `3.0.1` to `d8d524b66`.

### New features
- **Players and characters**
  - Full player feature for games.
  - Character and player management.
  - Player pin control.
  - Players' companions use the same manager as the master.
  - "Move into character".
  - Characters can be added and selected in the Map Editor.
- **Maps**
  - Photo on map.
  - New resize-map dialog.
  - Clear map button.
  - Generate a map during the game.
  - Map editing with Apple Pencil.
  - Map state-change dialogs and tips.
  - New photo popover.
- **Sync and platforms**
  - New iCloud sync feature.
  - External player screen on macOS.
  - 3D inline viewer and capture mode fixes.
- **Quick tools**
  - Quick Dice overlay, with a new location, buttons and a more readable colour scheme. The tvOS overlay was removed.
  - QuickLinker is back, and multiple copies of the same link in the quick editor are fixed.
- **AI**
  - Photo description and tagging with Foundation Models.
  - PDF/photo tagging evaluation tests.
- **Diagnostics**
  - Download-speed logs for players.
- **Intents and tests**
  - App Intent tests.

### visionOS and 3D
- The game master's dice work on the visionOS table.
- Fixes for window and table position, and for game options.
- Fixed the dice line view.
- Several smaller visionOS improvements.
- A 3D weather feature was added, then turned off again.

### Fixes
- **Battle rounds**
  - Opponents now join in 2D and 3D in all rounds.
  - Fixed battle-round start with opponents.
- **Maps and pins**
  - Pin location on the first shown map.
  - Audio repeat play.
  - Game map data was being deleted.
  - The map editor without an image is now disabled.
- **Characters**
  - Repair of old or broken character data.
  - Character sheet issues with old data.
  - Character-selection folder appearance.
  - Link generation for one character link per room.
- **Folders and imports**
  - Double or empty folders from game imports.
  - Duplicate items in folders with the same item id.
  - Folder and item delete now prunes folders.
  - Search and refresh after a move.
  - URL display.
- **UI**
  - Flicker in the entry editor and on selection, and state restoration.
  - iPhone drop.
  - iPad keyboard and resizing.
  - Search field sync between Inspector and Link window.
  - Port selection view layout.
  - Mac audio-player menu.
- **Platform**
  - TV game statistics and Game Center.
  - NSUserActivity error.
  - Core Spotlight indexer no longer throws errors.
  - Proxy and observer no longer count as game statistics.
  - Chart errors.
- Weather fixes.

### Audits and hardening
Most of the remaining commits apply findings from code audits. The audit numbers are as named in the commit messages.
- **App Intents** (audits 1–3): many fixes and additions, plus performance work.
- **Audits 22, 23 and 24**: concurrency, performance and cleanup.
- **Game / SharePlay audit**
  - Drain-queue cancel.
  - Journal hangs.
  - Concurrency issues.
  - Size limits.
  - Message handling (§3–§9).
- **Game, Photo and Audio audit**: §3, §5, §7 and §9 fixed. §7.3 is marked won't-fix.
- **Audio2 audit**: first bug fixes.
- Several SharePlay concurrency and loading fixes.

### Build, test and housekeeping
- Version bumped to 3.1 (build 631).
- Compiler switches removed; Xcode 27 is now the default.
- Fixes for unit-test flakiness, data races, CI test runs, warnings and a bundle-loader issue.
- Profile no longer takes arguments for debugging.
- Skills updated.
