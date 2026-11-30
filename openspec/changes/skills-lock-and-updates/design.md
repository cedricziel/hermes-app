# Design

## Context

Read in the Hermes source at the pinned revision (`openrpc/HERMES_REF`, `a428f534`): `hermes_cli/web_routers/skills.py` (`lock_skill`, `list_skill_hub_updates`, the `locked` row flag), `tools/skills_hub_install.py::check_for_skill_updates`, and the OpenAPI spec shipped with `hermes_api` at `185b62e4`.

Platforms: iOS, iPadOS, Android, macOS, Windows, Linux. Not watchOS. No native, entitlement, manifest or Xcode change. All routes need the dashboard sign-in; Hermes has no roles.

Invariants touched: an explicit `profile` on every call, the generated client only, no server text in telemetry, and a failed or lost write never reads as done.

## Server surface

No route has a response schema, so the generated methods return untyped JSON and the repositories parse it leniently.

### `GET /api/skills` (`getSkillsApiSkillsGet`)

Each row now also carries `locked` (bool, computed from the skill's directory name against `skills/.usage.json`). A missing or non-bool value reads as unlocked. The app never assumes locking from any other field.

### `PUT /api/skills/lock` (`lockSkillApiSkillsLockPut`)

Body `SkillLock {name, locked, profile?}`; query `profile`. Answers `{"ok": true, "name": "...", "locked": <bool>}` on success. `404` with `Skill '<name>' not found.` when no skill matches; `500` with `Could not lock '<key>': skills/.usage.json is damaged or not writable.` when the record cannot be written; FastAPI `422` for a malformed body. The effect is the same record `hermes curator lock` writes; the agent's write guards refuse edits while it is set, while the dashboard editor and the user's own editor stay allowed. The app writes the flag it sent and does not read it back: the answer's `locked` is the same value the route applied.

### `GET /api/skills/hub/updates` (`listSkillHubUpdatesApiSkillsHubUpdatesGet`)

Query `profile`. Answers `{"updates": [{"name", "identifier", "source"}]}` for hub-installed skills whose recorded source now has different content (the `hermes skills check` pass). Rows with a missing or empty `name` are skipped; `identifier` and `source` default to empty strings. The check is slow: it fetches every recorded source, so the desktop client allows 120 s and the app treats it as an explicit user action, not a page-open read. A bare `404` means the server predates the route; a detailed 404 is a profile or hub error and is shown.

### `POST /api/skills/hub/update` (`updateSkillsHubApiSkillsHubUpdatePost`)

Already used by the app. Body `SkillsUpdateRequest {profile?}`; query `profile`. Answers `{name: "skills-update", pid}` and starts the `hermes skills update` job; status comes from `GET /api/actions/skills-update/status`. It updates every hub skill, so the app offers one "Update all" action.

### `skills.changed` (gateway)

`ChangeSignalPayload`, no required fields. Hermes emits it when a skill root moves (an install, removal or edit elsewhere). The payload carries no identity, so the app treats it as an invalidation of the whole skills catalog for the active connection and profile, like `cron.changed`.

## State

### Lock write (`SkillsController`)

- The switch moves at once. The previous value is kept for the rollback.
- Writes are serialized across all skills: the second tap waits for the first write to finish. This matches the one-record sidecar the server writes and avoids lost updates.
- On failure the switch returns to the value on screen before the tap, and the screen shows the server's own reason when it gave one, else "Could not change the lock on <name>". The baseline is rebased on every tap made while nothing is in flight for that skill, so an external change seen by a reload is the value a later failure returns to; a queued tap keeps the baseline of the write before it. Each skill has its own newest-tap bookkeeping, so one skill's failure never skips its rollback because another skill was tapped.
- A reload that lands while the write is in flight keeps the tapped value on screen. A reload that started before a successful write still shows the written value. A failed write rolls back to the previous value even if a reload read something else meanwhile.
- Switching profile drops the pending lock state and never applies an answer to the new profile's list.

### Update check (`SkillsHubController`)

| Field              | Meaning                                                                      |
| ------------------ | ---------------------------------------------------------------------------- |
| `updates`          | `SkillHubUpdate` rows from the last successful check                         |
| `checkingUpdates`  | a check is in flight; one at a time                                          |
| `updatesFailed`    | the last check failed; the section offers Retry                              |
| `updatesChecked`   | a check answered; distinguishes "up to date" from "not checked yet"          |
| `updatesSupported` | false after a route-missing 404; the check row hides, "Update all" stays |

A check sent for profile A that lands after a profile switch or a new check is dropped. The screen drops the update rows and the checking state on every profile switch, even when Discover was never opened, so the new profile neither shows the old rows nor "Checking…", nor inherits "Up to date". A check does nothing while a hub job runs. When an update job ends with success, `updates` is cleared and `updatesChecked` stays true (the skills that were behind have been applied); the installed list and the hub catalog are reloaded as today. A failed or unknown job keeps the rows so the person can try again.

### Change invalidation

`SkillsScreen` registers the catalog read with `ChangeInvalidationBinding` using a new `InvalidationResource.skills`, the current profile and the `skills.changed` decoder. Each invalidation read advances the controller's generation, so a value written *before* the read started no longer shields its row and the fresh catalog wins; a write still in flight is shielded. The read captures that generation and the scope's profile; the snapshot applies only while the page is mounted, the profile is still current and no newer load started, and the controller rejects a stale generation or profile again when applying. A failing read turns a page still waiting for its first answer into the failed state with Retry; on a ready page it keeps the list. Applying it reuses the same pending-write merge as a normal load, so a filter, search, selection and an in-flight toggle or lock survive. A failure keeps the last list and reports nothing new: the page already has its failed state from the ordinary load.

## Presentation

- **Detail page:** a "Locked" switch row directly under "Enabled" in the same actions section. Title "Locked"; subtitle "The agent can no longer edit this skill. Your own edits still work." The switch is disabled while a lock write is in flight. Available for every source: locking a hub or bundled skill is still a valid guard against agent edits.
- **Installed list:** the existing subtitle gains "Locked" after the source and usage segments.
- **Updates section** (end of the Installed list, only with a hub and at least one hub skill):
  - not checked: "Check for updates" (the Mac keeps its bordered-button row).
  - checking: "Checking for updates…" with a spinner, disabled.
  - updates: header "{n} updates available", one row per skill (name; "From <source>" when known), then "Update all" (disabled while a job runs).
  - up to date: "Up to date", then "Check again".
  - failed: "Could not check for updates" with Retry.
  - route missing: no check row, "Update all" remains, so the old update path still works.

## Backend compatibility

- A skill row without `locked` is unlocked.
- A server without the lock route (a bare 404/405) hides the lock switch; a detailed 404 (`Skill 'x' not found.`) is shown as the write's reason.
- A bare 404 on the updates route hides the check row only; the update job route already exists on those servers.
- `skills.changed` from a newer server is harmless on a page that cannot decode it (it stays unclassified in the contract until this change, and the binding ignores unknown frames).

## Telemetry

- `skills.write` `{op: lock, result: ok|error}` from `SkillsController._log`.
- `skills.job` `{op: check_updates, result: found|none|failed|unsupported}` from `SkillsHubController`.
- No skill name, identifier, source, count or server text in either.
