# Design

## Context

Read from the Hermes source at `a428f5344f777ccafe389c79d5b09384abef1437`, the
revision `openrpc/HERMES_REF` pins, and confirmed by its own tests
(`tests/hermes_cli/test_dashboard_plugins_update_all.py`):

- `hermes_cli/web_routers/dashboard_ui.py` registers the three routes; all
  need the dashboard token and take no `profile` query parameter.
- `hermes_cli/plugins_auto_update.py` implements the switch and the run.
- `web/src/lib/api-plugins.ts` types the answers the run and the read return.
- `hermes_cli/web_server_dashboard.py` builds the hub rows; there is still no
  per-row "an update exists" flag.

### Server surface

`GET /api/dashboard/plugins/auto-update` answers
`{"auto_apply": false, "check_hours": 24}`. `PUT` takes
`{"enabled": true}` (`PluginAutoUpdateBody`), writes `plugins.auto_apply` for
the active profile and answers the new state. A managed install refuses with
`400` and a `detail` naming the package manager. `auto_update_state()` always
returns both fields, but the app requires a boolean `auto_apply` before it
shows a switch; a body without one is not a value the app read.

`POST /api/dashboard/agent-plugins/update-all` runs the unattended path
(`update_all_unattended`) and answers:

```json
{
  "results": [
    { "name": "netbox", "status": "updated", "detail": "" },
    {
      "name": "snapcompact",
      "status": "needs_review",
      "detail": "consent required"
    }
  ],
  "skipped": [
    {
      "name": "weather",
      "reason": "pip distribution; Hermes does not upgrade it"
    }
  ],
  "current": 3
}
```

`status` is `updated`, `current`, `failed` or `needs_review`; `needs_review`
means nothing changed and the plugin's own Update action walks the review.
The route has no response schema in the OpenAPI document, so the generated
method returns untyped JSON and the repository parses it by hand. Nothing is
hand-written and the client is not patched.

The hub still carries no "update available" field per row: `can_update_git`
only says a git checkout exists. The app therefore names the number of
installed plugins the server offers to update (the hub's `can_update_git`,
which the existing per-plugin Update action already uses) and says that Hermes
checks every plugin and holds back what would break the setup. It never claims
a pending update it has not read.

## States

`PluginsController` owns two independent machines beside the list.

### Auto-update

- `load`: loading, ready (`enabled`, `checkHours?`), failed, unsupported.
  `loading` shows no switch; `failed` shows a retry row; `unsupported` (404 or 405) hides the switch; `ready` shows it. A value is never assumed: no read,
  no switch.
- `save`: idle, saving, one write at a time. The switch moves optimistically;
  the answer's `auto_apply` is adopted. A 4xx rolls back to the value last
  shown and surfaces the server's `detail`. A lost answer (timeout, dropped
  connection, 5xx, a body without a boolean) rolls back, then reads once; the
  read's value is adopted, and the PUT is never sent again. A second tap while
  saving is ignored.

### Update all

- `idle`, `running`, `done` (with the parsed summary), `unconfirmed`, `failed`
  (a refusal with the server's text), `unsupported` (404/405; the action is
  hidden for the rest of the visit).
- One POST only: `updateAll()` returns immediately while a run is out.
- `done`: the installed list is refreshed once, after the answer, and the
  summary is shown. The refresh is a read; it is never part of the confirmation.
- `unconfirmed`: no answer, timeout, dropped connection, 5xx, or a 200 body
  that is not an object. The list is refreshed once, the app says the run may
  still be going on the server, and the confirmation is offered again. The POST
  is never resent.
- `failed` with a 4xx `detail`: that text is shown and the list is not refreshed.
- Telemetry: `plugins.update_all.ok` with the four counts, else
  `plugins.update_all.error` / `.lost` / `.unsupported`; and
  `plugins.auto_update.on` / `.off` / `.error` / `.lost`. No profile, plugin
  name, server text or reason is recorded.

## Presentation

`PluginsUpdateSection` is a plain-model widget (models and callbacks, no
controller, repository or l10n lookup outside itself) and sits above the
installed list in a `GroupedSection` with a header, following the settings kit:

- A `GroupedSwitchRow` "Update plugins automatically" with the check interval
  and the hold-back sentence; while saving its subtitle says so and the switch
  is disabled. A read failure is a `GroupedActionRow` with Try again; an
  unsupported server draws nothing.
- A `GroupedActionRow` "Update all" that names the count in its subtitle, shows
  a spinner and a `BusyBar` while running, and is disabled (with the reason)
  when the hub has no plugins.
- After a run an `AppBanner` carries the summary count in its title and the
  non-zero parts in its detail; below it a "This run" `GroupedSection` lists
  each named plugin with its status word and the server's detail, and each
  skipped plugin with its reason. The rows are display-only.
- The confirmation is the platform alert (`showConfirmDialog`), Cancel first
  and default.

No new colour, spacing, radius, font size or dialog helper: everything comes
from `GroupedActionRow`, `GroupedSwitchRow`, `AppBanner` and `GroupedSection`.
All new visible text is in `app_en.arb` / `app_de.arb`, with ICU plurals for
every count. The summary's per-plugin detail is server text, shown as given,
never logged or put in telemetry.

## Platforms

iOS, iPadOS, Android, macOS, Windows and Linux. No watchOS, native
entitlement, `Info.plist`, manifest or Xcode change. Targets follow the kit:
44 pt on iOS, 48 dp on Material, 28 pt on a Mac; the switch and the action row
are separate controls; above 2x text `GroupedActionRow` stacks its icon and
`GroupedSwitchRow` keeps its own switch.

## Invariants

- The three calls go through the generated `DefaultApi` on
  `authController.api!.raw`; no hand-rolled Dio and no edit of the package.
- No token, profile name, plugin name, server text or path reaches a span, log
  event, breadcrumb or the surface snapshot. Counts and fixed outcomes only.
- The POST is never resent; the PUT is never resent; a lost answer is settled
  by reading, as the app does elsewhere.
- The write routes carry no `profile`, as install, enable, disable, update and
  remove already do.
