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
- **A known slug is refused before the write.** The plugin's create is
  idempotent: posting the slug of an existing board would write the typed name
  onto that board instead of making a new one. The form is handed the slugs the
  app knows and refuses one of them, as it refuses a slug longer than the
  plugin's 64-character limit.
- **A late create leaves a newer pick alone.** An explicit board pick
  (`selectBoard`) counts in the controller; the switcher reads that count when
  the create starts and opens the new board afterwards only if no pick happened
  since. A list fallback (the current board was dropped or the first read
  failed) is not a pick, so the new board still opens. The list is reloaded
  either way.
- **Every board transition closes the inspector.** A listener on the controller
  closes the Mac inspector's task when the slug changes, so a fallback after a
  list read cannot fetch the old task for the new board.
- **A form opens only when the free slugs are known.** Both entry points wait
  for every list refresh already in flight and read the list first when it has
  never loaded; if that read fails or answers without a usable board list, the
  form does not open and the app says the names could not be checked. A failed
  refresh keeps the cached rows for display but marks names unchecked. Leaving
  the page, pushing a route over it, or pausing the app while that read runs
  opens nothing over what replaced it.
- **The status survives a broken body.** The create is a small hand-written
  POST (`HermesApiClient.createKanbanBoard`) that asks for a plain body,
  records the response status on the request before any decoding, and never
  follows a redirect. The managed client and the page-token replay read that
  recorded status, so a 401 whose body fails still recovers, and a retry's own
  answer is what counts. Only a 2xx whose body acknowledges the submitted slug
  counts as created; a followed sign-in page, another board's name or a lost
  answer is unconfirmed and keeps the name reserved.
- **Submitted slugs stay reserved.** A create reserves its slug until a loaded
  list shows it, so a second submission of the same or a long name that derives
  it is refused even while the create is pending or after its reload failed.
  Only a 4xx refusal frees the name; a lost or 5xx answer is reported as
  unconfirmed, keeps the name reserved, and tells the user to check the list
  before retrying.
- **Overlapping creates are counted, so only the latest submission opens its
  board.**
- **A list read is not discarded by a pick.** A board picked while a board-list
  read is in flight decides which board stays open; the read still applies, so
  a board it brings back is not lost from the switcher.
- **A grouped form, not an alert.** `GroupedDialog` with a
  `GroupedTextFieldRow` is the app's form language (export, import, task edit).
  It also gives the field an inline error slot, so the old snackbar for a name
  with no slug goes away; the error wraps rather than truncating.
- **The slug is shown while typing.** It is what the plugin, its CLI and other
  clients call the board; the plugin's desktop form previews it the same way.
- **The Mac switcher names the board in an outlined pill.** The toolbar is
  otherwise icon-only, but the owner asked for the name beside the glyph with
  an outline, and the subtitle then drops the duplicated name. The outline is
  the `outlineVariant` hairline at the 6-point radius the toolbar's controls
  use; the glyph is 14 points and the label takes a text-theme role. The pill
  is a fixed control, not a flexible slot, so the trailing actions keep the
  toolbar's 12-point inset: its widest is 220 points, 160 from 680 points of
  window width and 60 below, where the glyph and the chevron step out and the
  name ellipsizes.
- **The list is retried when the manager opens.** A failed list read at start
  used to hide the switcher for the rest of the session; opening "Manage
  boards…" now reloads it, and the switcher no longer disappears when the list
  is empty. A board-list read that is superseded by a newer one is discarded,
  so the manager's opening read cannot overwrite a create's reload.

## Accessibility

The Mac pill is one merged semantic control: label "Switch board", value the
open board's name, with the menu's popup action. The phone switcher keeps its
named icon button. The form is a `GroupedDialog`, so its title names the route;
the field carries its label, and the inline error is the field's error text.
Targets: the pill is 28 pt high (Mac pointer target), the dialog actions follow
the shared grouped footer.
