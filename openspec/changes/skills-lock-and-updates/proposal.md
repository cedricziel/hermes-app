# Proposal

## Why

Hermes 0.23 gives a skill two new pieces of state the app cannot see or change:

- A **lock** (`PUT /api/skills/lock`, the same record as `hermes curator lock`) stops the **agent** from editing a skill while leaving the user's own edits allowed. The installed-skills rows carry `locked`, and the detail page has nothing for it, so a person cannot tell why the agent stopped touching a skill or stop it themselves.
- **Hub update checks** (`GET /api/skills/hub/updates`, the `hermes skills check` pass) list the hub-installed skills whose upstream source moved. Today "Check for updates" actually runs the update job blind: the app cannot say which skills are behind, and cannot show the result before updating.

The gateway also emits `skills.changed` when a skill root moves. The app classifies it as a gap and does nothing, so a skill installed or removed elsewhere leaves the Skills page stale until it is reopened.

## What Changes

- **Lock switch** on the skill detail page, with copy saying the agent can no longer edit the skill while it is on and that the user's own edits still work. No confirmation; the write is optimistic, serialized one at a time, and rolls back visibly with a message on failure. The installed list marks locked skills in the row subtitle.
- **Updates available** state on the Installed tab: "Check for updates" now reads the hub update list, shows the skill names and their sources, and offers one "Update all" action (the server's hub update job updates every hub skill; the route takes no per-skill selection). Checking, up to date, failed and older-server states are all shown. The installed list is reloaded when the job ends, and the update list is cleared once an update job succeeds.
- **`skills.changed`** is decoded and routed like `cron.changed`: the Skills page registers its catalog read with the change-invalidation binding and refetches quietly when the frame arrives on the current connection and profile. The gateway contract table moves the frame from "gap" to transport.

## Non-goals

- Per-skill hub updates. `POST /api/skills/hub/update` applies every hub skill; the app does not invent a subset route.
- An upstream changelog per skill. The update route returns only `name`, `identifier` and `source`; "what changed" is which skills have a newer version and where they come from.
- Locking as a bulk action, a lock filter, or a lock badge on the Discover tab.
- A minimum Hermes version bump: an older server's bare 404 for the update route hides the check and keeps the existing update job available; a bare 404/405 on the lock route hides the lock switch; a row without `locked` reads as unlocked.

## Security and privacy impact

No new credential or storage. Skill names, identifiers and sources are shown on screen and held in memory only; they are never written to preferences, telemetry, breadcrumbs or the surface snapshot. The lock write sends only the skill name, the flag and the profile. App Lock already covers the screen through its normal presentation.

## Observability

- App event `skills.write` with `op: lock` and `result: ok | error`, alongside the existing `toggle`, `save`, `create`; a fixed op and outcome only, never a skill name. It counts lock writes and their failures.
- App event `skills.job` with `op: check_updates` and `result: found | none | failed | unsupported`; the bucket only, no list size or names. It shows whether the slow hub check works, which is the part most likely to fail silently.
- No span: both are ordinary short requests, and the update job already reports through `skills.job`.
- No breadcrumb: neither step explains a later crash on its own.
