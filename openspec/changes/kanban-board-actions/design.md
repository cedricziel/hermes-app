# Design

## Platforms

iOS, Android, macOS, Windows, Linux. No native file, entitlement, manifest or
Xcode project change; the work is Dart widgets and strings.

## Facts and states

- The plugin's boards route (`GET /api/plugins/kanban/boards`) always answers
  with at least `default`, and `POST /api/plugins/kanban/boards` is idempotent
  on a slug. A new board is not made current server-side unless `switch` is
  set; the app selects it locally after creating it, as the plugin's own
  desktop client does.
- A slug is `[a-z0-9][a-z0-9-_]{0,63}`. The app derives it by lowercasing and
  replacing every run of characters outside `a-z0-9` with a hyphen, then
  trimming hyphens. A name with no letter or digit derives nothing.
- The form states: empty (Create disabled, no footer), typed with a slug
  (footer `slug: ops-team`, Create enabled), typed without a slug (error under
  the field, Create disabled). Submitting closes the form with the trimmed name
  only when Create is enabled.
- The switcher states: a known board (its name in the pill), no board known
  (the page name "Boards" in the pill), and a list that has not arrived (the
  pill still opens, offering New board and Manage boards).
- The menu states: boards, then New board…, then Manage boards…; the open board
  is checked. With no boards it holds only the two entries.

## Decisions

- **One form, two entry points.** The switcher and the boards page call the
  same `showKanbanNewBoardDialog`, so the two paths cannot drift. The switcher
  opens the created board; the boards page reloads its list and stays.
- **A grouped form, not an alert.** `GroupedDialog` with a
  `GroupedTextFieldRow` is the app's form language (export, import, task edit).
  It also gives the field an inline error slot, so the old snackbar for a name
  with no slug goes away.
- **The slug is shown while typing.** It is what the plugin, its CLI and other
  clients call the board; the plugin's desktop form previews it the same way.
- **The Mac switcher names the board in an outlined pill.** The toolbar is
  otherwise icon-only, but the owner asked for the name beside the glyph with
  an outline, and the subtitle then drops the duplicated name. The outline is
  the `outlineVariant` hairline at the 6-point radius the toolbar's controls
  use; the glyph is 14 points and the label takes a text-theme role.
- **The list is retried when the manager opens.** A failed list read at start
  used to hide the switcher for the rest of the session; opening "Manage
  boards…" now reloads it, and the switcher no longer disappears when the list
  is empty.

## Accessibility

The Mac pill is one merged semantic control: label "Switch board", value the
open board's name, with the menu's popup action. The phone switcher keeps its
named icon button. The form is a `GroupedDialog`, so its title names the route;
the field carries its label, and the inline error is the field's error text.
Targets: the pill is 28 pt high (Mac pointer target), the dialog actions follow
the shared grouped footer.
