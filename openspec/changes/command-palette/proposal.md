# Proposal

## Why

Everything the app can do is reachable, but not quickly and not visibly. Commands live in the macOS menu bar and the iPad system menus, in toolbar and row menus, and in the Keyboard shortcuts page; Windows and Linux have no menu bar by default, so there a chord is discoverable only from the shortcuts page (F1) or the docs. Switching to a settings page, asking for a chat you half-remember, or finding a Kanban card takes several taps. A searchable list of what the app can do from the keyboard, built on the command model the menus already use, closes that gap without inventing a second source of truth.

## What Changes

- **One palette, three entry points.** ⌘K on macOS, Ctrl+K on Windows and Linux, and ⌘K on an iPad with a hardware keyboard open a centered palette over the main window. It closes on Escape, on a click outside, and when App Lock covers the app.
- **Commands come from the registry the menus use.** Results are the commands the screen in front currently offers, with the label the menu shows (so "Pin" is "Unpin" for a pinned chat), marked with the chord from `menuLayout`. Disabled commands are found only when the query names them, shown disabled with no chord, and explain why in the subtitle. Nothing is listed that the menu bar would not run.
- **Destinations.** The sidebar's destinations the server offers (Chats, Bots, Kanban, Schedules, Profiles, Server), plus Settings…, Keyboard Shortcuts, Connection Details, About, Sign Out… and the settings sub-dialogs the account menu opens. Results select the destination the sidebar would select.
- **Chats.** The palette searches the session search Hermes already serves for the sidebar (`/api/sessions/search`, the chat's profile, all profiles where the sidebar does), so a result shows the chat title, its profile and the matching text, and opens it. The query is sent while typing with the same bounds as the sidebar search: at least two characters, debounced, one in flight.
- **Content already loaded.** Kanban cards, schedules, skills and profiles are searched from the lists the app has loaded this session: no request is sent for a source that has not loaded, and an unvisited source says so in one line instead of waiting.
- **Keyboard and accessibility.** Typing filters; ↑ and ↓ move, Enter runs, ← and → do nothing (the field keeps the caret), Escape closes, and ⌘K / Ctrl+K while open closes. A fixed maximum of 50 results, grouped by kind, the selected row is announced with its label, its kind and its chord, and the field's live region says how many results match.
- **Discoverability.** A View menu item "Command Palette…" (⌘K) on macOS and in the iPad menus, and the same entry in the optional Windows and Linux menu bar; the Keyboard shortcuts page lists it automatically from `menuLayout`. The palette's own empty state shows the chord.
- **Old servers.** No new route. A server without session search simply offers no chat results; every other result is client-side.

## Non-goals

- iOS or Android phones. A chord is not how a phone reaches a palette, and a touch entry point needs its own discovery design; that is a separate change.
- Mac conversation windows and the quick panel. They are separate engines with their own command scopes and no sidebar, destinations or settings; a palette there would need a per-window command set. The main window only.
- Recents, ranking by use, fuzzy subsequence matching beyond word-prefix matching, synonyms, or an assistant that maps a sentence onto a command.
- A background index. Nothing loads data for the palette: the board, schedules, skills and profiles results are read from what their screens already hold.
- New backend routes, RPC methods, gateway calls, native entitlements, Spotlight or App Intents.
- A "Run again" history, persisted commands, or anything stored on the device.
- Adding commands to fix gaps the palette would expose, such as a missing "Show Settings" from a conversation window.

## Capabilities

### New Capabilities

- `command-palette`: the surface, its entry points and chords, which commands and results it offers, how the results are filtered and run, its keyboard and screen-reader behaviour, and what it does while App Lock covers the app.

### Modified Capabilities

- `macos-menu-bar`: the View menu gains "Command Palette…" (⌘K).
- `ipad-keyboard-commands`: the iPad menus gain "Command Palette…" (⌘K) and it appears in the list shown while ⌘ is held.

## Impact

- New `lib/src/command_palette/`: the controller (query, grouped results, selection), a source interface with one source per kind, plain-model widgets (overlay, field, group headers, result rows, empty and disabled states), and Widgetbook use cases.
- `MacCommandRegistry` gains a read-only view of the commands a screen offers (command, enabled, title), since the palette lists and explains them; `MacCommand` gains `commandPalette`; `menu_layout.dart` gains the View entry; `AppShell` registers the handler and shows the palette.
- `AppShell` owns the navigation and settings results; `ChatScreen` supplies chat search through the existing `ThreadSearch`; `KanbanScreen`, `SchedulesScreen`, the skills screen and the profiles page register a source while mounted.
- Localization: new strings in `lib/l10n/arb/app_en.arb` and `app_de.arb` under a new `@@x-area-command_palette` anchor.
- Docs: `docs/architecture/macos.md` (menus, windows) gains the palette; a new `docs/design-briefs/command-palette.md` holds the design brief and, after the pass, its record.
- No native, entitlement, Xcode or dependency change. No REST client change.
- Three stacked PRs: A, the palette with commands (Mac, Windows, Linux; iPad chord in the same PR because the menu entry is shared); B, destinations and chats; C, board cards, schedules, skills and profiles.

## Security and privacy

- Chat titles, snippets, board card titles, schedule names, skill names and profile names appear in an in-memory list only. They never reach a breadcrumb, span, log event, preference, file or the surface snapshot, and are dropped when the palette closes.
- The palette sends the typed query only through the existing session search the sidebar uses, with the same profile scoping and debounce. Query text is never logged; no new request, route or credential is introduced.
- App Lock: the palette cannot open while the app is covered, it closes if the lock engages while it is open, and its results are dropped with it. It is not part of the app-switcher cover or the surface snapshot.
- No token, secure-storage or sign-in change.

## Observability

- Breadcrumb `palette.opened`, with no attributes: a user step that explains a later crash and shows the palette is found and used.
- Breadcrumb `palette.run` (`kind`: `command`, `destination`, `chat`, `board_card`, `schedule`, `skill`, `profile`; `index` bucket of the selected row): which kind of result people pick, never its label, id or the query.
- Log event `palette.search.failed` (`source`: `chats`; `outcome`: `error`, `timeout`, `unsupported`): a search that failed or is not served, worth counting.
- No span: the only request is the existing session search, which already carries the chat repository's request span. No new attribute holds user content.
