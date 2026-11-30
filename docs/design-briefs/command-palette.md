# Design brief: Command palette

Change: `openspec/changes/command-palette/`. Read its `design.md` for the facts (the command registry the menus use, the route, the sources, the keyboard rules); this brief is the visual and copy pass.

## Design status

Brief written 2026-11-29. **The Claude Design pass has not been run**: this session has no Artifact tool, so no canvas exists and no board has been drawn. This section becomes "Design (done)" — canvas link, boards, decisions, corrections — before any palette widget is wired. Until then this file is the input for that pass, not a record of one.

## Who and why

Someone at a keyboard on a Mac, Windows, Linux or an iPad with a keyboard case. They know roughly what they want — "rename", a chat they half-remember, a card they saw yesterday — and want one keystroke and a few letters to get there. On Windows and Linux it is also the only place a command's chord becomes visible without opening Settings.

The palette is not a browser of everything. It is a fast list of what this screen can do now, plus the few places and items a person names.

## What it is

One overlay card over the main window. Not a screen, not a page, not a detent sheet, and not a second navigation system: every row ends in something that already exists (a menu item, a sidebar row, a chat, a screen's own open action).

Three presentations, one widget:

| Platform       | Card                                                                                      | Rows  | Look                                  |
| -------------- | ----------------------------------------------------------------------------------------- | ----- | ------------------------------------- |
| macOS          | 560 pt wide at most, 36 pt field, 12 pt radius, 1 px border, soft shadow, 25% scrim       | 28 pt | system font, `ChordKeys` key caps     |
| Windows, Linux | 560 pt at most, 48 dp field, 16 dp radius, Material elevation 3, 32% scrim                | 48 dp | Material, chord words (`Ctrl`, `Alt`) |
| iPad           | 560 pt at most, 44 pt field, 12 pt radius, centred in the visible area above the keyboard | 44 pt | as macOS                              |

Centred horizontally; vertically the card starts at about 15% of the window height (not vertically centred) so the list grows downward and the field does not jump. Maximum height: the smaller of 480 pt and 60% of the window. On iPad the card sits within `MediaQuery.viewInsets` so the keyboard never covers the rows.

## The card

Top to bottom, inside 8 pt padding:

1. **Field.** Leading search glyph, hint "Type a command or search", 15 pt. Trailing, only while the query is empty: the chord that opened it, as `ChordKeys` caps (⌘K on Apple, Ctrl K on Material). No clear button: Escape closes, and a clear button would be a second target next to the caret.
2. **List**, grouped. Group header: 11 pt, uppercase, muted, 8 pt above and 4 pt below. Rows: 8 pt horizontal padding, 8 pt radius; selected row is `--h-surface-high` with the label at full contrast; an unselected row's label is `onSurface` and its detail is muted.
3. **Footer**, only while there is at least one row: 28 pt strip, muted 11 pt: "↑↓ to move · Enter to run · Esc to close" on the left, the count on the right ("12 results", "1 result"). The count is the field's live region, drawn here.

Row anatomy: a 16 pt kind glyph, the label, an optional detail on the same line when it fits and under the label when it does not, then the chord caps at the trailing edge. Never more than two lines of text.

| Kind        | Glyph                                             | Detail                                                                       |
| ----------- | ------------------------------------------------- | ---------------------------------------------------------------------------- |
| Command     | the menu's own icon if it has one, else `command` | none, or the reason when disabled                                            |
| Destination | the sidebar's icon for it                         | none                                                                         |
| Chat        | `chat_bubble_outline`                             | profile · the matching text with the matched run in the semibold body colour |
| Board card  | `view_kanban`                                     | the column                                                                   |
| Schedule    | `schedule`                                        | next run                                                                     |
| Skill       | `auto_awesome`                                    | none                                                                         |
| Profile     | `person`                                          | none                                                                         |

## States

Draw every one of these on the canvas:

- **Just opened.** Empty query, Commands only, 8 to 10 rows: a thread is selected so Pin/Rename/Copy transcript/Archive/Delete appear with their chords; New Chat, Find, Settings, Keyboard Shortcuts below. The field has focus and a caret; no row is selected until the first arrow press (Enter with nothing selected runs nothing).
- **Query with all four groups.** Commands (2), Destinations (2), Chats (3), Content (2). The first row is selected.
- **A disabled command.** No chat selected, query "delete": Delete… dimmed to 40%, no chord, detail "Select a chat first", not selectable by Enter. Show it in a group where the neighbours are enabled.
- **No results.** One centred `StateMessage`-style block: glyph `search_off`, "Nothing matches.", and a second line "Try a command name, a chat or a card." No "Clear" button; Escape is the way out.
- **Chat search in flight.** The Chats group header with one skeleton row (the shared `LoadingSkeleton` bar), the other groups intact.
- **A source not loaded.** The Content group header, then one muted row with no target: "Open Kanban to search its cards."
- **A group cut by its cap.** Ten rows, then a muted 11 pt line "Showing the first 10".
- **Largest text** (the app's largest setting). The card is at its height cap, rows wrap to two lines, the chord caps drop under the label, the footer wraps or drops to one line.
- **Dark.**
- **German** (the rail: a long compound command label).
- **App Lock** is not a state of the palette: it closes. Draw nothing for it; the brief says so instead.

## Keyboard and screen reader

- Typing filters; ↑/↓ move and wrap; Enter runs the selected row; Escape closes; ⌘K or Ctrl+K closes; ←/→ move the caret. Tab leaves the card (focus trap ends at the field, since there is one input).
- The field is labelled "Search commands and content"; the count is a polite live region. When the selection moves by key, announce "Rename…, Commands, ⌘R" once; a pointer hover announces nothing. Rows are exposed with label, group and chord, and a disabled row says why.
- Reduced motion: the card appears and disappears with no fade. Otherwise a 100 ms fade and 4 pt rise.

## Copy (English; German follows in the ARB pass)

- Hint: "Type a command or search"
- Groups: "Commands", "Destinations", "Chats", "Content"
- No results: "Nothing matches." / "Try a command name, a chat or a card."
- Footer: "↑↓ to move · Enter to run · Esc to close"
- Count: "{n} results" / "1 result"
- Cut group: "Showing the first {n}"
- Not loaded: "Open Kanban to search its cards." / "Open Schedules to search your schedules." / "Open Skills to search your skills."
- Disabled reasons: "Select a chat first", "Sign in to change this", "Not available here"

## What the app already has that this reuses

- `ChordKeys` (`lib/src/navigation/widgets/chord_keys.dart`) for every key cap, so the palette and the Keyboard shortcuts page draw chords the same way.
- `chordsOf` / `macChordOf` / `desktopChordOf` (`lib/src/navigation/keyboard_shortcuts.dart`) for the text and the platform rules.
- `StateMessage` for the no-results block, `LoadingSkeleton` for the in-flight row, `AppIcons` for the glyphs, the theme's tokens for every colour and radius, `Dialog`-level surface and shadow from the existing alert presentation.
- Not reused: `GroupedList` and its rows (settings rows with values and chevrons, wrong density), `SettingsSearchField` (settings padding, no chord), `CommandRow` (a copyable shell command, unrelated).

## New components needed

| Name                 | What it is                                                          | Closest existing                                                   |
| -------------------- | ------------------------------------------------------------------- | ------------------------------------------------------------------ |
| `PaletteCard`        | the overlay frame: field, list, footer, height cap, platform sizing | `GroupedDialog` (frame only), `AdaptiveDialog` (presentation only) |
| `PaletteField`       | the input with the search glyph, hint and the opening chord         | `SettingsSearchField`                                              |
| `PaletteResultRow`   | one row: glyph, label, detail, chords, disabled state, selection    | `GroupedRow` (wrong shape), `CommandRow` (unrelated)               |
| `PaletteGroupHeader` | the small uppercase group label                                     | none                                                               |
| `PaletteFooter`      | the keys hint and the result count                                  | none                                                               |

Everything else is a `Text` or a `SizedBox` over tokens.

## For the design pass: boards

Row 1, Mac (light): just opened; all four groups; disabled command; no results; search in flight; source not loaded; group cut.
Row 2, Mac (dark): all four groups; no results; largest text.
Row 3, Windows and Linux: just opened (48 dp); all four groups; no results.
Row 4, iPad: just opened with the keyboard up; all four groups; largest text; German.
Row 5, details: row anatomy at 1x and at the largest text (label, detail, chords, disabled); the footer and count with 1, 12 and 50 rows.

## Open questions for the owner

- The card's vertical position: 15% from the top (proposed) or centred.
- Whether the footer's key hint stays at the largest text size or gives way to the count alone.
- Whether the iPad version should also open from a touch target (proposed: no, chord only, since every row is reachable another way).
