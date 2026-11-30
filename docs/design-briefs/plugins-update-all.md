# Design brief: plugin update controls

Change: `openspec/changes/plugins-update-all/`. Read its `design.md` for the
server facts (routes, answer shapes, states); this brief is the visual and copy
pass for the Installed tab.

## Design (done): brief recorded, canvas not run

The Claude Design canvas was not reachable from the session that built this
change, so no canvas was created. The owner runs that pass before the screen is
considered final. What follows is the recorded brief and the decisions this
change follows, so a later pass can correct it rather than start over.

Scope: two controls at the top of the Installed tab of the Plugins screen.
No new screen, no new tab, no bar action.

## Who and why

The person who runs Hermes on their own server. They have several agent plugins
installed — some from the catalog, some from a Git URL — and want them current
without opening each plugin and tapping Update. They also want to decide
whether Hermes applies safe updates by itself, and they need to understand that
Hermes holds back an update that would widen a plugin's access or fail its
safety scan.

They are often on a phone, with no terminal. The two controls answer three
questions: can I update everything at once, did it work, and is Hermes updating
by itself?

## Placement

The section is the first group of the Installed list, above the plugin rows,
with the header "Plugin updates". It scrolls with the list. It appears on a
loaded or empty list, not while the first load is spinning, and not on an old
server (404).

- **iPhone / Android phone:** full-width group; the update-all row is a
  `GroupedActionRow` (44 pt touch target, 48 dp on Android); the switch row is a
  `GroupedSwitchRow`.
- **iPad, wide Android, Windows, Linux:** the same column in the Plugins
  screen's group list; no second pane.
- **Mac:** same rows under the Mac toolbar. The row is 28 pt minimum, Return or
  Space on the focused Update all row opens the confirmation, Escape cancels.
- **Largest text:** the action row stacks its leading icon and spinner above its
  text above 2x; the switch row keeps its switch; the summary banner's action
  would stack (none is passed here). German at 3x on a 320 pt phone is checked
  in the catalog use case.

## Rows and states

### Auto-update switch

| State       | Look                                                                                                                                                                                                                     |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| loading     | no switch row (never assume a value)                                                                                                                                                                                     |
| ready, off  | "Update plugins automatically", switch off, subtitle "Hermes checks every 24 hours and installs the updates that need no review. Updates that would break your setup are held back. Updated code loads in new sessions." |
| ready, on   | the same, switch on                                                                                                                                                                                                      |
| saving      | the switch keeps its new position, dimmed and disabled; subtitle "Saving…"                                                                                                                                               |
| refused     | switch back to the last shown value; the server's `detail` as the row's error line, or "Could not change auto-update" when it gave none                                                                                  |
| lost answer | switch back; error line "Couldn't confirm the setting. Pull to refresh."; one read follows                                                                                                                               |
| read failed | a `GroupedActionRow` titled "Try again" with "Couldn't read this setting."                                                                                                                                               |
| old server  | nothing                                                                                                                                                                                                                  |

`check_hours` is shown only when the server answered it. A whole number reads
"every 24 hours"; 1 reads "every hour".

### Update all

| State                    | Look                                                                                                                                            |
| ------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| idle, plugins can update | title "Update all", subtitle "2 plugins can update."                                                                                            |
| idle, none can           | title "Update all", subtitle "Hermes checks every installed plugin for updates."                                                                |
| no plugins               | disabled with the same line, so the reason is visible                                                                                           |
| running                  | title replaced by "Updating plugins…", spinner, `BusyBar`, not tappable                                                                         |
| done                     | banner "Updated 2 plugins" (success) or "No plugins needed an update"; detail lists the non-zero parts: "1 needs review · 1 skipped · 1 failed" |
| done, nothing moved      | banner "No plugins needed an update", neutral or success tone when there were no failures                                                       |
| refused                  | banner in the error tone with the server's text, tone error                                                                                     |
| lost answer              | banner in the warning tone: "Couldn't confirm the update" / "It may still be running on the server. Pull the list down to check."               |
| old server               | the action disappears from the section                                                                                                          |

### Confirmation

The platform alert (`showConfirmDialog`), Cancel first and default, the
confirming button plain (not destructive):

- Title: "Update all plugins?"
- Message when at least one plugin can update: "2 plugins can update. Hermes
  also checks the rest and holds back updates that would break your setup."
- Message otherwise: "Hermes checks every installed plugin and updates the ones
  with an update. Updates that would break your setup are held back."
- Buttons: Cancel / Update all.

The confirmation counts the plugins the hub says it can update (`can_update_git`,
the same flag the per-plugin Update action uses). It does not claim a pending
update the app has not read; the POST covers catalog re-pins too, and the text
says Hermes checks the rest.

### Summary rows

A "This run" `GroupedSection` under the banner, only when the answer named at
least one plugin. One `GroupedRow` per result:

- name as title, status word as value: Updated / Already up to date / Needs
  review / Failed / Finished (an unknown status)
- the server's `detail` as the subtitle, up to two lines; nothing when empty
- skipped plugins: name as title, "Skipped" as value, the reason as subtitle

Footer: "Updates that need review are held back. Use the plugin's own Update
action to review one." Only when at least one needs review.

## Accessibility

- Status is icon plus word, never colour alone (`AppBanner` and the row values).
- The running row is a live region (`GroupedActionRow` does it); the finished
  banner announces its title politely.
- The switch, the action row and the "Try again" retry row are each their own control with a
  name; the switch's name includes the title on the row.
- Targets: 44 pt iOS, 48 dp Material, 28 pt Mac; the action row uses
  `touchTargetButtons` for its status buttons.
- All text scales with no cap. Counts use ICU plurals in English and German.

## Shared kit (reuse, do not invent)

`GroupedSection`, `GroupedActionRow`, `GroupedSwitchRow`, `GroupedRow`,
`AppBanner`, `showConfirmDialog`, `AppIcons.refresh`. No new colours, spacing,
radii, font sizes, dialogs or sheets. The section itself is one new plain-model
widget, `PluginsUpdateSection`, so the catalog can show every state.

## Copy added

All in the `@@x-area-plugins` block of `app_en.arb` and `app_de.arb`: section
header, switch title and subtitles (with and without hours, saving, read
failure, retry, confirmed/refused/lost lines), Update all title, running line,
count lines, confirmation title and two messages, banner titles and detail
parts, the status words and the review footer.

## New components needed

None. The one new composition is `PluginsUpdateSection`, built from the shared
kit; its Widgetbook use cases show idle, running, partial failure, lost answer,
refusal, switch off/on/saving, read failure and oldest phones at 3x in German.

## Not covered by this brief

- The canvas pass and its artboards (owner's step).
- A device or real-backend look (the PR records what was not verified).
- Any per-plugin review flow: `needs_review` is shown and points at the plugin's
  existing Update action; this change does not add a consent or scan sheet.
