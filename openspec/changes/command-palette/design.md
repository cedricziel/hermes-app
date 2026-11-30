# Design

## Context

See `proposal.md` — Why. The facts this design builds on:

- Every action the menus can run is a `MacCommand` in `lib/src/macos/mac_commands.dart`. A screen offers commands by wrapping its content in `MacCommandScope`; `MacCommandRegistry` keeps the registrations and resolves, per command, the innermost or latest registration with priority, so `handlerFor` is already the definition of "the screen in front offers this". `MacCommandScope` also unregisters its screen on iPadOS (`PlatformChrome.ios`) while its route is not current, and stays registered on macOS behind a pushed route.
- `menu_layout.dart` holds each command's label and chords for the Mac, the iPad and Windows and Linux, and `keyboard_shortcuts.dart` turns them into the cells the Keyboard shortcuts page and the desktop menu bar show. `DesktopCommandShortcuts` binds the Windows and Linux chords from `menuLayout` and deliberately ignores every chord while a modal route is open.
- The sidebar's chat search is `ThreadSearch` (300 ms debounce, one answer kept by a generation counter, activity-gated through `canWork`) over `HermesChatRepository.searchThreads` (`GET /api/sessions/search`, `q`, `limit`, `profile`). It is created by `ChatController` with a recent-search store.
- The shell (`AppShell`) owns the destination list (`_Destination.chat|bots|kanban|schedules|profiles|server`), selects with `_selectByUser`, and builds each destination lazily (`_opened`), so a screen's data exists only after it was visited. `Settings…`, Keyboard shortcuts, About, Connection details and Sign out are already commands.
- The menu lists in `openspec/specs/macos-menu-bar` and `openspec/specs/ipad-keyboard-commands` already lag `menu_layout.dart` (Reload, Back, Forward, Enclosing Folder, Show Files, Previous and Next Change, Save, Change Folder and Export are in the app's menus and not in those lists). This change adds its View item as a new requirement in each capability instead of rewriting the enumerations, and reports the staleness rather than folding an unrelated rewrite into this one.

## Platforms and invariants

- Platforms: macOS, Windows, Linux and iPadOS (hardware keyboard). No iOS or Android phone, no watchOS, no conversation windows or quick panel.
- No native change: the Mac menu bar, the iPad menus and the optional Windows and Linux menu bar all read `menu_layout.dart`, and their chords come from `DesktopCommandShortcuts` and the platform menus. No entitlement, manifest or Xcode project change.
- Invariants touched: App Lock (the palette cannot open covered, and drops its rows when the lock engages), privacy of user content (nothing is stored or logged), and API layering (no new call; the one request is the existing generated session-search method). Auth and secure storage are untouched.

## Goals / Non-Goals

**Goals:**

- One palette in the main window on macOS, Windows, Linux and iPadOS with a hardware keyboard, whose commands cannot drift from the menu bar.
- Commands, destinations, chats and loaded content in one list, grouped and keyboard-first.
- No new request beyond the chat search the sidebar already makes, and no new place where user content is stored.

**Non-Goals:**

- No palette on iOS or Android phones, in Mac conversation windows or in the quick panel; no touch-only entry point.
- No background loading or index: a source only reports what its screen holds now.
- No click-through from the palette into a screen's internals beyond what its existing open action does.

## Decisions

### 1. The palette lists the registry, not a second command list

The command group is built from `MacCommandRegistry` at open, through one new read: `List<OfferedCommand> offeredCommands()`, which returns each command with a handler, whether it is enabled and the handler's title. Labels and chords come from `menuLayout` (`menuEntryOf`, `chordsOf`, `_withoutEllipsis`), so a row reads exactly what the menu reads, including the "Unpin" case and any title override. Running a row calls the `onInvoke` captured with it, not `registry.invoke`, because:

- on iPadOS a modal route unregisters the chat's scope, so by the time the palette is open the registry no longer resolves the chat's commands, and
- the callback is the same closure the menu would run, so the behaviour is identical by construction.

`MacCommand.commandPalette` is added, with a View entry in `menu_layout.dart` (⌘K, Ctrl+K) so the Mac menu bar, the iPad menus and the optional Windows and Linux menu bar all gain it, and the Keyboard shortcuts page lists it from the same table. Its handler is registered by `AppShell` and does nothing while a modal route is already in front (the shell's `ModalRouteObserver`), so it cannot stack over a dialog. Alternative rejected: a separate palette command table — it would drift, and the disabled-command explanations would be invented twice.

### 2. The palette is a modal route with its own chord handling

It is a `PopupRoute` over the root navigator: a 560 pt wide card (full width less 32 pt margins on a narrow iPad), a text field, a grouped list capped at 50 rows. A route is the smallest thing that gives focus trapping, a barrier and back/Escape for free.

Consequences designed around:

- **The desktop chord does not reach a modal route.** `DesktopCommandShortcuts` ignores chords while a modal route is open, so the route binds ⌘K itself (Meta+K, and Control+K on Windows and Linux) above the field to close. On macOS the menu item's handler toggles closed as well, and on iPadOS the item is disabled while the palette covers the chat, which is why the route's own chord is the one that matters there.
- **The Mac menu item stays enabled while the palette is open** (the shell's scope stays registered), so its handler must toggle, not push a second palette.
- **A Mac conversation window is key:** nothing changes, because the main window's menu commands are routed to the key window by `ConversationWindowsMenu`; that scope registers `commandPalette` with no callback, so the View item is disabled there and ⌘K does nothing. The quick panel sets no menu bar and starts no palette.

### 3. Results are a plain model with per-kind sources

```dart
enum PaletteKind { command, destination, chat, boardCard, schedule, skill, profile }

class PaletteResult {
  final PaletteKind kind;
  final String label;
  final String? detail;       // profile, column, schedule state
  final String? matchText;    // the chat snippet, already split into match parts
  final List<ShortcutChord> chords;
  final bool enabled;
  final VoidCallback onRun;
}
```

A `PaletteSource` reports a group's label, whether it has loaded anything, and `List<PaletteResult> resultsFor(String query)` — synchronous, because everything but chats is already in memory. Sources register in a `PaletteSources` registry the shell provides, the same way screens register commands; a source unregisters when its screen disposes or its route is covered on iPad. This keeps the palette free of imports into Kanban, Schedules, Skills and Profiles, and means an unvisited destination simply has no source.

- **Commands** — the registry snapshot (decision 1), including disabled ones (matched and drawn, never run).
- **Destinations** — the shell registers the destinations it offers, each selecting through the existing sidebar callback. Settings, Keyboard shortcuts, About, Connection details and Sign out are already commands, so they are not repeated here.
- **Chats** — `ChatScreen` registers a source that owns a **second** `ThreadSearch` on the same repository, profile and `searchAll` wiring, without a recent-search store and never calling `remember` (a palette query is not a saved search). `ChatController` creates it next to the sidebar's `search`, with the same activity gate, and recreates it when the profile changes, so the palette never touches the sidebar's field or results. Creating a second `ThreadSearch` reuses the debounce, generation and "blank sends nothing" rules instead of reimplementing them.
- **Content** — `KanbanScreen` (cards with their column), `SchedulesScreen` (schedules), the skills list and the Mac profiles page register a source while they hold data. Each builds its rows from the list it holds; the controller cuts a source's rows at its group cap (10) and the total at 50. A source that is on screen but has not loaded returns no rows and `loaded: false`, which the overlay renders as one line ("Still loading…") instead of an empty group; a screen that was never visited registers no source and contributes nothing, so nothing is fetched for it.

### 4. Matching and ordering

A small `palette_match.dart` folds case and diacritics with an explicit map (no new dependency), then matches on word prefixes of the label and the detail, exact label first, then prefix, then secondary text. Group order is fixed: Commands, Destinations, Chats, Content. Per-group caps (20 commands, 10 destinations, 10 chats, 10 content rows) keep one group from crowding out the others, and the overlay says "Showing the first N" when a group was cut. With an empty query only commands are shown, in menu order: opening the palette is a command picker first and a search second.

### 5. Keyboard, focus and screen readers

The text field autofocuses, and the route wraps the card in `Shortcuts`/`Actions` that map Arrow Up/Down to the selection and are nearer the field than `DefaultTextEditingShortcuts`, so the caret never moves for those keys while Left and Right keep it. Enter runs through the field's `onSubmitted` and the actions map; Escape is a `DismissIntent` the route handles. The selection is announced with `SemanticsService.sendAnnouncement` (label, group, chord) only when the selection moves by key, and the field is a polite live region reporting the result count. `PaletteResultRow` is a `Focus`-free, semantics-provided row with the same label, group and chord; pointer selection and tap run the row.

### 6. Presentation and platform differences

Same overlay on all three platforms; it is a keyboard surface, not a sheet, so it does not become a detent sheet on iPad. Sizes: 560 pt wide at most, 60% of the window height at most, rows 28 pt on the Mac and 44 pt on iPad, Material look with 48 dp rows on Windows and Linux. Reduced motion opens it without a fade. Largest text: rows wrap and the list scrolls; the card grows to its height cap.

### 7. App Lock, lifecycle and privacy

The palette opens only while the app is unlocked and the main window is signed in. It closes on `AppLockController.covered`, on a sign-out and on a server change, and drops its rows with it. No query, title, snippet, card, schedule, skill or profile name is written anywhere: not to preferences (the palette's `ThreadSearch` has no store), not to breadcrumbs, spans or logs. Nothing is added to the surface snapshot, notifications or the app-switcher cover.

### 8. Observability

- Breadcrumb `palette.opened`, with no attributes, in the open path: the menu item and the chord run the same handler, so a source value would be a guess.
- Breadcrumb `palette.run` (`kind`, `index`: a 0-based bucket of 0, 1–2, 3–5, 6+) where a row runs. Kinds are the enum names; the row's label, id and the query are never included.
- Log event `palette.search.failed` (`source`: `chats`, `outcome`: `error`, `unsupported`) through `AppEventLogger`, once per open, when the chat search fails or the server lacks the route. A failure worth counting, not a span: the request itself already carries the chat repository's span.

## Risks / Trade-offs

- **Snapshot vs live registry** → an iPad palette cannot see live command changes while it is open; a command run from the snapshot acts on the same screen, and the palette closes first. Accepted: commands do not change while a modal is up on iPad by design.
- **Captured closures outliving their screen** → the palette closes on sign-out, server change and App Lock, and every handler already checks its own state; a stale tap is not sent to the server.
- **⌘K is taken from any future "clear" binding** → the chord is added to `menu_layout.dart` once and the Keyboard shortcuts page shows it; a conflict would be a menu-level duplicate, which the layout makes visible.
- **Two `ThreadSearch` objects per controller** → more timers and one more request per palette search. Mitigation: the palette's object exists per chat screen, searches only while the palette is open (started and ended with it), and the default 300 ms debounce keeps typing from sending more than the sidebar does.
- **Chat search sends the query to the server** → the same route, profile and limit the sidebar uses; nothing new is exposed. The route's absence is a quiet empty group, not an error.
- **Content groups only after a visit** → the hint line is the honest state; a background index is out of scope and would fetch data the user did not ask for.
- **A very large board** → the controller caps each source's rows at its group cap (10) before building the list, so the overlay never draws thousands of cards.
- **App Lock** → an open palette is dropped on lock; the lock's cover already sits above the shell, and closing the palette keeps the unlock state from revealing a stale list.
- **Two menu specs lag the menu bar** → the gap predates this change (see Context) and is reported for the roadmap; the palette's own requirement states the item, so this change adds no new drift. A separate docs-only change can bring both lists up to `menu_layout.dart`.

## Migration Plan

None: a new surface with no data migration, no preference, no route, no native change. It ships dark until the menu entry and chord are in place, and each stacked PR leaves the app shippable (A adds the palette with commands; B adds destinations and chats; C adds content sources).
