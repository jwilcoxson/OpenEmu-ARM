# SwiftUI migration plan

Written 22 December 2026, from a read of the code on `remove-github-ci` (05016782b). The app was not run for this review, so anything about runtime behaviour is marked as something to test.

## Status

Phases 1 to 8 were carried out on the `swiftui-migration` branch on 22 December 2026. The rest of this document is the original plan. Differences and what is left:

- **Simpler looks than planned.** The controller illustrations, console icons, Settings tab icons and nearly all other custom artwork are gone. Screens use text and SF Symbols. Only the app icon and the document icon remain.
- **The sidebar groups consoles by manufacturer**, oldest first. The dates are in `Models/SystemCatalog.swift`.
- **Grids** use a wrapped `NSCollectionView` with SwiftUI cells. `LazyVGrid` was not benchmarked against it.
- **The library window shell and toolbar stay in AppKit** (`LibraryController`, `LibraryToolbarDelegate`). `NavigationSplitView`, `GameLauncher`, `LibraryModel` and `GameSessionModel` were not needed.
- **The old screens were replaced directly**, not kept behind a switch for a release.
- **Not done:** the final macOS 12 to 26 release, the String Catalog, unit tests for the models, snapshot and UI tests, menu lookups by position, and `OEAlert`. Touch Bar code stays, because some Apple silicon MacBook Pros have one.
- **Not measured:** frame pacing and input latency, VoiceOver, light mode, right-to-left layout and physical controllers.

## 1. Recommendation

Migrate the app from the outside in. Keep the AppKit app shell and the game window, and replace everything else with SwiftUI hosted in `NSHostingController`, one screen at a time. The app stays shippable after every phase.

| Area | Target |
|---|---|
| Settings, About, setup assistant, homebrew, import issues, shader parameters, blank slates | SwiftUI |
| Sidebar, library list view, toolbar | SwiftUI |
| Library grids (games, save states, screenshots) | `NSCollectionView` wrapped for SwiftUI, with SwiftUI cells; pure SwiftUI only if the phase 0 spike passes |
| In-game controls bar | SwiftUI content inside the existing AppKit child window |
| Game picture, game window, documents, app delegate, main menu | Stay in AppKit |

The largest gain is removing the ImageKit library grid. It is about 5,700 lines of Objective-C built on `IKImageBrowserView` and private ImageKit headers, and it already needs a launch workaround dating from macOS 10.14 (`OECollectionViewController.m:687`).

### Decided

**Minimum macOS version: macOS 27** (22 December 2026). The app targets macOS 12 today. What this means:

- The new code uses current SwiftUI directly: `@Observable`, `Table` column customization, `ContentUnavailableView`, `onKeyPress` and the system glass styles. No fallbacks.
- There is one SwiftUI version to test.
- The roughly 74 existing availability checks can be reviewed and mostly removed.
- Anyone on macOS 12 to 26 stays on the last release before the change. That release needs to be a good one, because it is the last they get.

**Custom looks: retired**, including the controller illustrations. **Setup assistant: replaced** with one welcome screen.

## 2. What exists today

The app target has no SwiftUI at all. It has 26 xibs, one storyboard, and view code in both Swift and Objective-C. Strings are localized into 16 `.lproj` folders.

### Library window

| Screen | Files | Notes | Size |
|---|---|---|---|
| Window shell | `MainWindowController` | Swaps library, setup assistant and docked game by hand, and calls view lifecycle methods itself. Also holds the game launch and error flow | L |
| Categories and toolbar | `LibraryController`, `LibraryToolbar`, `LibraryToolbarDelegate`, `GridSizeSlider`, `OESearchField` | Forwards actions by selector to the visible tab. Child controllers enable and disable toolbar items directly | M |
| Sidebar | `SidebarController`, `SidebarHeaderView`, `SidebarItem` | Consoles and collections, inline rename, context menus, drops of games and files | M |
| Games grid and list | `OEGameCollectionViewController`, `OECollectionViewController`, `OEGridView`, `OEGridCell`, `OEGridGameCell`, `GameTableView`, `RatingCell` | ImageKit grid plus a cell-based table | XL |
| Save states and screenshots | `OEMediaViewController`, `OEGridMediaItemCell` | Default path; same ImageKit base | L |
| Newer save states and screenshots | `ImageCollectionViewController`, `SaveStateViewController`, `ScreenshotViewController`, `CollectionView` | `NSCollectionView` version, off by default behind two Debug switches | Reuse |
| Unfinished newer games grid | `GameCollectionViewController` | In the repo but **not compiled into the app target** | Reference |
| Homebrew | `HomebrewViewController`, `HomebrewCoverView`, `HomebrewOutlinedButton` | Remote XML feed, featured games and table | M |
| Import progress and issues | `GameScannerViewController`, `GameScannerButton` | Panel under the sidebar plus a sheet; cell-based table | M |
| Blank slates | `BlankSlateView`, `BlankSlateSpinnerView` | Per-system help, drop target | S |

### Settings

| Pane | Notes | Size |
|---|---|---|
| Window | Toolbar tabs, animated resizing, key sequence that reveals the Debug pane | S |
| Library | Folder location, reset warnings, available systems | S |
| Gameplay | Six toggles and a shader picker | S |
| Controls | Controller picture, button list, live HID capture, player and device pickers | XL |
| Cores | Table with install and update buttons | S |
| System Files | BIOS table with drag and drop | M |
| Debug | Data-driven list of toggles, pickers and maintenance actions | S |

### Game

| Screen | Notes | Size |
|---|---|---|
| Game picture | `OEGameLayerView` in OpenEmuKit hosts a remote layer through `CALayerHost` (private API) and forwards mouse events | Keep |
| Game window | Integer-scale snapping, custom full screen animation, adaptive sync | Keep |
| Controls bar | Child window that never becomes key, fades out, and builds nine menus | M |
| On-screen notifications | Small image overlay with VoiceOver announcements | S |
| Shader parameters | Outline view bound with KVO, presets, copy and paste | M |

### App-wide

- **Alerts:** `OEAlert` is a custom 858-line alert with input fields, progress, HTML text and suppression keys. There are about 60 `runModal` calls in compiled code, counting open panels and system alerts. 16 are in `OEGameDocument`.
- **Menus:** `Main.storyboard`, routed through the responder chain. `MainWindowController` finds menus by position (`item(at: 3)`, `item(at: 5)`) and items by tag, so moving a menu breaks it silently.
- **Touch Bar:** five controllers, plus alerts.
- **Accessibility:** explicit support is concentrated in `ControlsKeyButton`; the grid and custom buttons have very little.
- **UI tests:** none. The four test files cover bundled resources, importing and game info.

## 3. Problems found during the review

These affect the plan. Problems 1, 2, 4, 5 and 6 were fixed in code on 22 December 2026; 3 and 7 remain.

1. **The setup assistant can offer cores this fork does not ship.** It downloads upstream OpenEmu's core list (`OECoreListURL`), lists every core that is not installed, and ticks them all by default. The Cores pane uses the same list. This fork bundles one core per system and strips core update feeds at build time. Fixed: setup and the Cores pane now only know about bundled cores.
2. **First launch depends on the network.** The assistant waits for that download and otherwise offers only Retry or Quit.
3. **The intro animation uses Quartz Composer and OpenGL**, both long deprecated.
4. **Turning on the new save states view and relaunching looks unsafe.** `LibraryController.swift:176` gives the save states tab the *screenshots* identifier, so later lookups can find the wrong tab or none. Fix it before using these views as a base.
5. **`LibraryController.viewWillDisappear` calls `super.viewWillAppear()`** (`LibraryController.swift:227`).
6. **"Check for Updates…" uses upstream OpenEmu's update feed** (`SUFeedURL` in `OpenEmu-Info.plist`). It cannot tell users about this fork's releases. Point it at a feed for this fork that states the minimum macOS version, or remove the menu item.
7. **Some menu actions are empty**, including New Smart Collection and New Collection Folder. Remove them instead of porting them.

## 4. Target design

### Structure

```
OpenEmu/
  UI/
    Library/     sidebar, grid, list, homebrew, import issues
    Settings/    one file per pane
    Game/        controls bar, notifications, shader parameters
    Welcome/  About/  Shared/
  Models/        @Observable view models
  Bridges/       hosting controllers and NSViewRepresentable wrappers
```

Keep the existing Xcode project. Moving to XcodeGen or Swift 6 at the same time would make regressions much harder to trace. Consider stricter concurrency checking afterwards; it applies to the whole target, not to single files.

### State

- **`LibraryModel`** (`@Observable`, main actor): category, sidebar selection, view mode, grid size, search text and selection. It replaces the toolbar's direct coupling to child controllers and `OESidebarSelectionDidChange`.
- **`GameSessionModel`**: paused, volume, full screen, save states, discs, display modes and capabilities. `OEGameDocument` writes to it; the controls bar reads it.
- **`ImportModel`, `CoresModel`, `ControlsModel`, `ShaderModel`**: adapters over the existing `ROMImporter`, `CoreUpdater`, `OEBindingsController` and `ShaderControl`. These wrap the current delegate, KVO and notification APIs, so the engine code does not change.
- **Settings**: `@AppStorage` with the **existing key names**, so nobody loses preferences. Defaults must still be registered in `AppDelegate`; `@AppStorage` defaults must match them.

### Core Data

- Keep the stack and schema. The UI context is a main-queue child of a private writer context.
- Drive views from `NSFetchedResultsController` inside the models. Use `@FetchRequest` only for small lists.
- Pass `NSManagedObjectID` through selection, drag and drop, and async work, never managed objects across threads.
- Many labels are computed (`displayName`, `status`, play time). SwiftUI will not notice those changing by itself, so build small value types for rows (`GameRow`) and refresh them on context changes.

### Actions and focus

- Menu commands keep using the responder chain. Each `NSHostingController` subclass implements the same `@objc` selectors and forwards them to its model. This keeps `Main.storyboard` working throughout.
- Replace menu lookups by position with outlets or identifiers in phase 1.
- Send all "start this game" and "load this state" requests through one `GameLauncher` protocol, extracted from `MainWindowController`.

### Alerts

Do not convert all alerts at once. `AppDelegate` turns off game input while a modal window is open, so changing modality can change input behaviour.

1. SwiftUI screens use `.alert` and `.confirmationDialog`, with the existing suppression keys.
2. Add an async wrapper over `OEAlert` for shared flows.
3. Replace `OEAlert` internals with `NSAlert` plus an accessory view. The synchronous flows in `OEGameDocument` (closing, missing BIOS, core switching) stay AppKit.

### Localization

Keep the current `.strings` files and keys during the migration. Many SwiftUI strings must name their table (`OEControls`, `MainMenu`, `Debug`, `ControlLabels`), because `Text("…")` only looks in `Localizable`. Nib titles are currently translated by a runtime `localizeTitle` attribute, which disappears with each nib. Move to a String Catalog at the end, as its own change.

## 5. Phases

Each phase is one or more pull requests into `main`. New screens sit behind a Debug switch until they reach parity. Delete the old screen in the release after the new one becomes the default.

### Phase 0: Groundwork and spikes

- Agree on the two open decisions in section 1.
- Fix problems 1, 2, 4, 5 and 6 from section 3 (done).
- Publish a final release for macOS 12 to 26 with those fixes. Tag it and keep a branch for it in case it needs an urgent fix.
- Then raise the target to 27.0 in the app project, both places in `Scripts/build-arm64.sh`, and the README. `LSMinimumSystemVersion` follows the project setting. The other core build scripts can stay at 12.0, because a lower minimum still loads.
- Remove availability checks that are now always true, as a separate change with no behaviour changes.
- Capture baseline screenshots of every screen in light and dark, and write the parity checklists in section 7.
- Create a large test library (about 5,000 games) with a script.
- **Spike A, grid:** compare `LazyVGrid` with a wrapped `NSCollectionView`. Test scrolling, rubber-band selection, arrow keys, type-to-select, inline rename, drag out, cover art drop and pinch to zoom.
- **Spike B, controls bar:** check that SwiftUI buttons, sliders and menus work in a window that never becomes key, over a running game in full screen.
- **Spike C, HID capture:** check that a SwiftUI Controls pane receives controller and keyboard input reliably.

**Exit:** each spike has a written result. Run them on macOS 27 only. If Spike A shows no clear win for `LazyVGrid`, use the wrapped collection view.

### Phase 1: Foundations

- Add the hosting base classes, `Shared/` styles, localized text helpers and the settings key list.
- Extract `GameLauncher` and its error handling from `MainWindowController`.
- Replace menu lookups by position and tag.
- Convert **About** as the first full example.

**Exit:** About ships in SwiftUI, and game launching behaves as before.

### Phase 2: Settings, except Controls

- Order: Gameplay, Library, Cores, System Files, Debug.
- Mix old and new panes in the existing window by keeping the `PreferencePane` protocol. Replace the window itself last.
- Keep the notification that opens a named pane; the sidebar and the game window use it.
- Port the Debug pane's data-driven list almost directly.
- Limit Cores to showing cores and versions. The rest of the install code in `CoreUpdater` can then go; it now only updates cores another OpenEmu left in Application Support.

**Exit:** five panes in SwiftUI, five nibs removed, all preferences preserved.

### Phase 3: Standalone screens

- Welcome screen, replacing the setup assistant, its Quartz Composer layer and the `Finite` dependency.
- Homebrew, with its parsing moved into a testable loader.
- Import progress and the issues sheet.
- Blank slates.
- Shader parameters and preset naming.
- Available systems picker, shared by Settings and the sidebar popover.

**Exit:** no OpenGL or Quartz Composer code left in the app's UI. The OpenGL renderers in OpenEmuKit are separate and stay.

### Phase 4: Save states and screenshots

This is the rehearsal for the games grid.

- Build the shared grid component with SwiftUI cells, sections by game, and a thumbnail loader based on `ImageCacheService`.
- Add a cost limit to that cache. It records costs today but sets no limit.
- Cover search scopes, Quick Look, sharing, rename, delete, copy, drag out and Show in Finder.
- Remove `OEMediaViewController`, `OEGridMediaItemCell` and the two old Debug switches.

**Exit:** both categories use the new grid by default for one release.

### Phase 5: Games library

- **List:** SwiftUI `Table` with sorting, column visibility and star ratings. Import the old saved column state once.
- **Grid:** the phase 4 component plus ratings, status badges, missing-file indication and cover art drops.
- **Context menu:** one shared definition for grid and list, covering play, save states, rating, cover art, consolidate, collections, rename and delete. Option-click currently swaps Play Save State for Delete Save State; make Delete a normal item.
- **Sidebar:** SwiftUI `List` with sections, rename, context menus and drops.
- **Shell:** `NavigationSplitView` with a SwiftUI toolbar and search. Do this last, after the grid and list are stable.
- Delete the ImageKit stack, its private headers and the related bridging header entries.

**Exit:** no ImageKit code. The large library meets the performance targets in section 7.

### Phase 6: Controls settings

- Controller picture with highlight and hit testing, as a SwiftUI view with an animated mask.
- Button list generated from each system's control page list.
- `ControlsModel` owns capture: selected key, repeated and ignored events, player and device.
- An `NSViewRepresentable` provides first responder and forwards key events.
- Move the capture rules (`shouldRegister` and related state) into the model with unit tests **before** replacing the view.

**Exit:** bindings work on keyboard and at least two controller types, and existing bindings are unchanged.

### Phase 7: In-game UI

- Replace `GameControlsBarView` with SwiftUI in the existing `GameControlsBar` window. Keep the window's fade, positioning and multi-display logic.
- Keep building its menus as `NSMenu` at first, because their items target the document through the responder chain.
- Replace the notification overlay with a SwiftUI view that does not accept clicks.
- Leave `OEGameLayerView`, `GameWindowController` and `OEGameDocument` in AppKit.

**Exit:** no change in frame pacing or input latency against the baseline.

### Phase 8: Clean-up

- Remove unused custom controls, nibs, images and the retired look switches.
- Move strings to a String Catalog.
- Drop Touch Bar code, or rebuild the useful parts. Apple silicon Macs with a Touch Bar exist (the 13-inch MacBook Pro), so note this in the release notes.
- Consider moving the main menu into code.

Moving to the SwiftUI `App` lifecycle is **not** planned. The app relies on a custom `NSApplication` subclass (Spotlight and modal tracking for game input), `NSDocumentController` and window restoration. The change would carry real risk and give users nothing.

## 6. Order and dependencies

```
0 Groundwork ─ 1 Foundations ─┬─ 2 Settings ─────────────── 6 Controls ─┐
                              ├─ 3 Standalone screens                   ├─ 8 Clean-up
                              ├─ 4 Media grids ─ 5 Games library ───────┤
                              └─ 7 In-game UI ──────────────────────────┘
```

Phases 2, 3, 4 and 7 do not depend on each other. Phase 5 needs phase 4, plus the blank slates and import panel from phase 3. If you want the biggest technical risk gone first, do phase 4 straight after phase 1.

## 7. Checking the work

**Automated**

- Unit tests for each model: selection, search, sorting, capture rules, menu contents, homebrew parsing and import state.
- Snapshot images of key views in light, dark and a long-text language such as German.
- A few UI tests: launch, select a system, search, switch view, open each Settings pane.
- GitHub Actions was just removed from this branch, so these run locally. Add them to the release script.

**By hand, for each screen**

- Every action in the old screen's menus, toolbar and context menus
- Keyboard only, then VoiceOver
- Light and dark, Reduce Motion, larger text
- Drag and drop in each direction
- State kept after relaunch
- Right-to-left layout in Arabic

**Performance targets for the 5,000-game library**

- Scrolling stays at the display's refresh rate with cover art loading.
- Switching systems and typing in search feel immediate, and are no slower than the current build.
- Memory settles after scrolling through the whole library.

**Game checks after phases 1, 5 and 7**

- Start, pause, save, load, change disc and quit
- Docked and separate windows
- Full screen on one and two displays
- Controller input while Settings, an alert or Spotlight is open

## 8. Main risks

| Risk | Response |
|---|---|
| SwiftUI grid is too slow or lacks selection behaviour | Default to the wrapped `NSCollectionView`; decide with Spike A |
| Game input breaks when focus or modality changes | Keep modal alerts in game flows; run the game checks |
| Controls bar takes focus from the game | Spike B; keep the non-key window |
| Preferences or column layouts lost | Reuse keys; import old state once; test with an existing profile |
| Core Data objects used after deletion or on the wrong thread | Object IDs and row values only |
| Users on macOS 12 to 26 are left behind | Final release with the early fixes; state the requirement in the README and release notes |
| Two versions of screens drift apart | Freeze features on the old one; delete it one release later |
| Upstream merges become harder | Accept it for UI files; keep changes out of OpenEmuKit and the SDK, which are submodules |

## 9. First pull requests

1. Done in the working tree: the tab identifier and `viewWillDisappear` bugs.
2. Done in the working tree: upstream cores are no longer offered, setup works offline, and the update menu item opens this fork's releases page.
3. Publish the final release for macOS 12 to 26.
4. Raise the minimum to macOS 27 and remove the old availability checks.
5. Add the test library script and baseline screenshots.
6. Run the three spikes on throwaway branches and record the results here.
7. Add the hosting foundations and convert About.
