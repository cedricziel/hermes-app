# Proposal

## Why

Hermes 0.23 lets a person apply every plugin update in one unattended pass
(`POST /api/dashboard/agent-plugins/update-all`) and opt into a background
auto-update switch (`plugins.auto_apply`, read and written through
`/api/dashboard/plugins/auto-update`). The app can only update one plugin at a
time from its details, so a server with several git or catalog installs needs
one visit per plugin, and a server that applies updates by itself gives the app
no way to show or change that choice. Updates that would break the setup are
held back on the server; the app must say so rather than imply everything moved.

## What Changes

- The Installed tab of the Plugins screen gets a "Plugin updates" group above
  the list:
  - **Update all**: one confirmation that names how many installed plugins the
    server offers to update and says that updates which would break the setup
    are held back; then a single unattended POST, a progress state, one refresh
    of the installed list, and a summary of what updated, what needs review,
    what was skipped and what failed, with a row per plugin when the server
    answered with one. The POST is never resent.
  - **Auto-update switch**: read from `GET /api/dashboard/plugins/auto-update`
    and written with `PUT` (`auto_apply`, `check_hours`). The switch is shown
    only after a read; a failed save rolls it back and says why; a lost answer
    is confirmed with one read and never by sending the PUT again.
- Both controls are hidden when the server has no such route, and the
  update-all action is not offered when the hub lists no plugins.
- The update-all answer is parsed leniently (unknown statuses are kept as
  "finished"), and a run that produced no per-plugin rows still refreshes the
  list and says the run finished.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `plugins`: the installed-plugin management gains the unattended update-all
  run and the auto-update switch, including their confirmations, progress,
  summaries, lost-answer behaviour and old-server fallbacks.

## Impact

- `lib/src/plugins/`: the repository gains `loadAutoUpdate`, `setAutoUpdate`
  and `updateAll`; `PluginsController` gains the auto-update state, the switch
  write and the update-all run; a new plain-model `PluginsUpdateSection` widget;
  `InstalledTab` composes it and asks the confirmation. No new dependency:
  the three calls are generated methods of the published `hermes_api` client,
  reached through `authController.api!.raw`.
- `lib/l10n/arb/app_en.arb` and `app_de.arb`: new `@@x-area-plugins` strings.
- `widgetbook/plugins_use_cases.dart`: use cases for the new widget (idle,
  running, partial failure, lost answer, switch on and off, auto-update load
  failure, saving, largest text).
- Tests: repository, controller (lost answer and switch rollback), widget,
  screen, workflow and the Widgetbook catalog.
- Observability: log events `plugins.update_all.<outcome>` with counts only,
  and `plugins.auto_update.<state>`; no profile, plugin name or server text.
- No native, entitlement, manifest or Xcode change.
