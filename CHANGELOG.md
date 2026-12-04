# Changelog

All notable changes to Mullion are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); Mullion uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- **Snapping stopped working after docking or undocking a display.**
  macOS could disable the mouse event tap and Mullion never re-armed
  it; grid clicks also resolved against stale display geometry. The
  tap is now re-armed and grid clicks are hit-tested live.
- **The grid could stay on screen after you let go of ⌃⌥.** If macOS
  had the event tap disabled at that moment, the release was never
  seen and the grid stayed painted until the next click. Re-arming the
  tap now re-reads the live modifier state.
- **Clicking the grid snapped into the wrong zone when zones
  overlapped.** The click now lands in the zone drawn on top.
- **Every snap triggered a full configuration reload about a second
  later.** The config watcher now ignores Mullion's own history writes.
- **An arrangement's "default layout" only took effect after a dock or
  undock.** It was missing when Mullion launched with that arrangement
  already connected, ignored when you changed the default of the
  arrangement you were using, and kept after the displays stopped
  matching any saved arrangement. It now follows the live match.
- **A config file with a typo could be overwritten with defaults.** If a
  hand-edited `layouts.json` (or any other config file) could not be
  parsed, Mullion fell back to defaults and the next edit saved over your
  file. It now logs the failure and copies the unreadable file aside as
  `<name>.json.unreadable-<timestamp>` before saving.
- **An edit made just before quitting could be lost.** Changes are saved
  half a second after the last edit, and nothing saved them on quit.
- **Capturing a workspace could file a window under the wrong layout's
  zone.** When several layouts matched a display, the capture used the
  first one in file order, so restoring moved the window into that
  layout's zone instead of the one you snapped it to. It now tries the
  layout that governs the display first.
- **A zone's focus hotkey couldn't find windows you'd placed with the
  mouse.** Drag-to-snap and grid clicks recorded the placement but not the
  per-zone focus list, which only hotkey and menu snaps fed.
- **The overlay accent kept the first wallpaper's tint all session.**
  It now recomputes when a display's wallpaper changes.
- **Every click anywhere asked the app under the cursor which window it
  was.** Drag-to-snap looked the window up on each left click, inside the
  mouse event tap, so an app slow to answer could stall the tap until
  macOS switched it off. The lookup now happens only for a drag made with
  the drag-snap modifier.
- **Windows could land a point off their zone.** Zones that don't divide
  the screen evenly (thirds, halves under an odd-height menu bar, an odd
  gap) produced fractional targets that macOS rounded down. Zone edges
  are now snapped to whole points, so neighbouring zones stay flush.
- **Windows jumped around when a dock dropped a display for a moment.**
  A display that disconnected and came back a couple of seconds later
  briefly matched a different saved arrangement, and Mullion restored
  that arrangement's workspace straight away. macOS then moved
  everything back when the display returned. Workspace auto-restore now
  waits until the displays have stayed the same for 4 seconds, and a
  display that comes back within that time restores nothing: macOS puts
  those windows back itself.
- **Check for Updates offered the version you already had.** Releases
  kept their build number at 1, and Sparkle compares build numbers, so
  every release looked older than its own appcast entry. Releases now
  use their version as the build number.
- **Running the unit tests started a second, fully working Mullion.**
  The tests run inside the app, so a test run added a menu bar item,
  a second mouse tap and duplicate hotkeys next to an installed copy,
  seeded default bindings into your real configuration, and could
  auto-restore a workspace and move your windows. As a test host the
  app now starts without any of that.
- **An edit could undo itself a moment later.** Every config write wakes
  the file watcher, which reloads every config file. An edit still in
  its half-second save delay (an arrangement rename, a binding, a
  setting, the window just snapped) was replaced by the older file, and
  that older version was then saved back. Reloads now keep an edit that
  hasn't been saved yet. If you hand-edit the same file in that half
  second, Mullion keeps its own edit and saves yours beside it as
  `<name>.json.conflict-<timestamp>`.
- **A zone's focus hotkey stopped working after you closed a window.**
  If the window most recently placed in a zone was closed while its app
  kept running (one Terminal window of several), the hotkey kept trying
  to raise that closed window and never reached the other windows in
  the zone. Closed windows are now skipped.
- **Cycling hotkeys mixed up windows that had the same title.** A
  binding with several zones keeps a separate position for each window,
  but windows were told apart by app and title. So a second Finder or
  terminal window with the same title carried on from the first
  window's position, and a window whose title changed (a browser
  switching tabs) started over. Each window now keeps its own position.

## [1.0.1] - 2026-09-10

### Fixed

- **Snap-by-index hotkeys (⌃⌥1–⌃⌥0) snapped into the wrong layout, or
  appeared dead.** When more than one layout matched a display, the
  governing layout was chosen by declaration order in `layouts.json`.
  On a display with several matching layouts the hotkeys resolved
  against whichever was declared first, so they either moved windows
  into another layout's zones or — when that layout had fewer zones
  than the index requested — did nothing at all and logged only at
  debug level, which is indistinguishable from an unbound key.
- **The arrangement editor's "default layout" picker had no effect.**
  The chosen layout was persisted and logged on every arrangement
  match, then discarded. It now decides which layout governs.
- **Adding a layout for a display could silently do nothing** if an
  existing layout for that display was declared earlier in the file.

### Changed

- Layout resolution is now one shared code path used by the grid
  overlay, drag-to-snap, and snap-by-index, so the zones drawn on
  screen are always the zones a hotkey snaps into. Precedence is: the
  active arrangement's default layout, then the most specific display
  predicate (a layout pinned to one display beats one matching any
  wide display, which beats a catch-all), then declaration order.
- Requesting a zone index a layout doesn't have now logs at notice
  level with the layout that answered and its zone count.

## [1.0.0] - 2026-05-26

First public release. Mullion is a window manager for ultrawide and
superwide displays — Rectangle/Magnet/Loop treat a 32:9 or 49" screen
as one big 16:9; Mullion treats it as the wide canvas it actually is.

### Added

- **Zone engine.** User-defined rectangular zones per display, saved
  as named layouts. Layout-level outer margins and inner gap. Snap
  the focused window into a zone by hotkey, with cycling and
  per-zone sticky focus.
- **Ultrawide-first preset layouts.** Asymmetric zones, 6-pane grids,
  1/4-1/2-1/4 splits, center-stage + side rails.
- **SwiftUI layout editor.** Live aspect-correct preview, axis
  presets, fill-gap actions, drag-to-reorder zones, per-zone hotkey
  badges.
- **App rules.** Per-app default zones with learned placements, plus
  a `compatibilityProfile` escape hatch for AX-resistant apps.
- **Drag-to-snap.** Mouse-driven overlay shows zone targets while
  you drag a window; release inside one to snap.
- **Hold-modifier grid overlay.** Press the configured modifier to
  surface the active layout's zones as a wallpaper-tinted overlay.
- **Arrangements.** Multi-display setups are detected as a tuple;
  per-arrangement default layouts switch automatically when you
  plug in or unplug a display.
- **Workspaces.** Named captures of every window's layout + zone
  assignment, restorable on demand or auto-triggered when an
  arrangement becomes active.
- **Auto-update via Sparkle 2.** Signed EdDSA appcast at
  `https://jchigg2000-git.github.io/mullion/appcast.xml`. Manual
  check from the menu bar.
- **Onboarding.** Accessibility permission is requested on first
  launch and re-surfaced if a hotkey fires without trust.

### Known limitations

- A handful of apps with hard min-size constraints (Discord and
  similar Electron apps, Finder in fullscreen Spaces) silently
  ignore AX resize requests. The mover reports success because the
  AX call returned, but the window snaps back to its enforced size.
- Settings UI for the drag-snap / grid-overlay modifier keys is
  pending; for now edit `~/Library/Application Support/Mullion/settings.json`
  directly.
- Wallpaper tint for the grid overlay is sampled once per display
  on first show and cached; changing wallpaper requires an app
  restart to refresh.

[1.0.0]: https://github.com/jchigg2000-git/mullion/releases/tag/v1.0.0
