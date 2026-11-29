# Kanban board actions in the switcher

## Why

Creating a board is three taps deep: switch-board menu → "Manage boards…" →
the boards page's New board button. The new-board prompt is a bare alert that
looks unlike the app's grouped forms, and the Mac toolbar's board switcher is
an unlabelled glyph even though the toolbar has room to say which board is
open. The owner reported the nesting as the reason they could not create a
board.

## What changes

- The board switcher's menu gains "New board…", directly above
  "Manage boards…". Choosing it opens the new-board form and, once the plugin
  accepts it, opens the new board.
- The new-board form becomes a grouped form with a name field, a live preview
  of the slug the plugin will store, Cancel and Create. Create stays disabled
  until the name leaves a slug the plugin accepts and no known board uses; Enter
  creates. No dialog opens for a board that cannot be named, and an existing
  board is never renamed by a create.
- A late create answer reloads the board list but does not take back a board the
  user picked while it ran; an older board-list read never replaces a newer one.
- The Mac toolbar's board switcher shows the open board's name beside the board
  glyph inside a hairline outline, like the toolbar's other pickers. The board's
  name leaves the toolbar subtitle, which keeps the profile filter and the task
  count, so it is not said twice.
- The switcher is offered even before the board list has loaded; creating a
  board itself waits for a successful list read, so no name can reuse a slug
  the app has not seen yet.

## Non-goals

- Renaming a board keeps its alert prompt; only naming a new one moves to the
  grouped form.
- The phone layout keeps its icon-only switcher; the name is shown on the Mac
  toolbar, where the screenshot was taken.
- No project picker (`project_id`), board icon, colour or default workdir:
  those stay with the plugin's own dashboard.

## Security and privacy

None. No new request, token, stored value or log line; the name and slug already
went to the plugin. The slug preview is derived on the device from the typed
name.

## Observability

None. A pure UI change; the existing Kanban request spans and the refusal path
already cover the board write, and the spec's rules make spans, logs and
breadcrumbs carry no board name.
