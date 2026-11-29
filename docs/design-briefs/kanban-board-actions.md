# Design brief: Kanban board actions

Change: `openspec/changes/kanban-board-actions/`. Its design.md holds the
facts and the states; this brief records what the change looks like and why.

## Design (done)

The owner's request on 2026-11-29 is the design source: the create flow was too
nested ("can we add 'New Board' to this context menu here?"), the prompt
"looks like an old iphone menu", and the Mac switcher should name its board
with "the icon and the name … surrounded by a little outline". No Claude Design
canvas was produced for this change: the session had no Artifact tool. The
states were judged in the Widgetbook and on the workflow screenshots
(`build/workflow_screenshots/kanban-macos-{large,compact}` and
`kanban-extras-boards-*`). A canvas can be added before merge if the reviewer
wants one; nothing below depends on it.

Decisions:

- **Menu.** The switcher menu lists the boards, a divider, "New board…", then
  "Manage boards…". Text only, no leading glyph: the board rows carry check
  marks, and an icon column of its own would misalign the two entries.
- **Mac switcher.** A 28 pt pill: board glyph (14 pt), the open board's name
  (label-medium role, on-surface), and a 12 pt chevron, inside a hairline
  `outlineVariant` border at the 6 pt toolbar radius. The label truncates with
  an ellipsis at 220 pt. With no known board it reads "Boards". The toolbar
  subtitle drops the board name it used to repeat and keeps "all profiles ·
  N tasks".
- **New-board form.** A `GroupedDialog` like board export and import: title
  "New board", one section with a `GroupedTextFieldRow` (label "Name", hint
  "Board name", autofocused), the derived slug as the section footer
  (`slug: ops-team`), and Cancel / Create in the footer. Create is disabled
  until the name leaves a slug the plugin accepts (at most 64 characters) that
  no known board uses; an impossible, too long or taken name shows the field's
  error text instead of a snackbar, wrapping as far as the message needs (a
  20-line ceiling, far above the real wrap). The taken slugs are read at submit
  time, so a board that arrives while the form is open still refuses its name.
  Enter submits.
- **A taken name is refused, not posted.** The plugin's create is idempotent,
  so posting an existing slug would rename that board; the form is given the
  slugs the screen knows and refuses one of them.
- **The toolbar pill adapts.** It stays a fixed control so the trailing actions
  keep the toolbar's 12 pt inset on wide windows: its widest is 220 pt, 160 pt
  from 680 pt of window width and 60 pt below, where the chevron steps out and
  the name ellipsizes. When the scaled label would not fit the 28 pt control
  (about 1.5× text), the label steps out and the glyph stays; the board's name
  remains the control's accessibility value. A 400 pt window with a long board
  name and a 390 pt window at 3× text are regression cases.
- **The pill takes the keyboard ring.** The Mac popup's own focus fill is
  cleared by the theme, so the pill is wrapped in the shared 2 px outside ring,
  which shows on keyboard focus only.
- **Where a created board goes.** From the switcher, the new board opens. From
  the boards page the list reloads and stays, as before. Both paths share the
  one form.

Copy added: "New board…" (menu entry), "Board name" (field hint), "slug: {slug}"
(footer).

Checked by screenshot: the Mac toolbar at 1280, 1160, 680 and 400 pt wide
(pill, no overflow; the workflow's large flow is 1160x760, and 1280 was produced
with `WORKFLOW_SIZE=1280x760`), the grouped form empty, long-named, taken and
invalid, the board list on a phone and a wide window, light and dark where the
workflow runs them. Not checked: the Mac menu opened, the claude.ai canvas
viewer, real devices.
