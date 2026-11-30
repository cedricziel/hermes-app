# Design brief: Skills lock and hub updates

Change: `openspec/changes/skills-lock-and-updates/`. Read its design.md for the server facts and the state machine; this brief is what the visual design pass needs.

## Design (not run in this session)

The Claude Design canvas was not reachable from the implementation session (no Artifact tool), so this brief is the record and **running the pass on the Hermes App design system is the owner's step**. Nothing here changes a settled design rule; the states below reuse the existing Skills screen widgets.

When the pass runs, it should cover:

- Skill detail, actions section: unlocked, locked, locking (switch disabled), failed lock (message), iOS/Mac/Material, light/dark, largest text, German.
- Installed list row: unlocked and locked ("Locked" in the subtitle), a long description that pushes the locked word onto a second line.
- Updates section: not checked, checking, one update, several updates with long names, up to date with Check again, failed with Retry, older server (Update all only); job bar above the list while the update job runs; iOS/Mac/Material, light/dark, largest text, German.

## Who and why

A person running Hermes on their own machine, using the app as its remote. They come to Skills to see what the agent knows how to do, to switch something off, or to keep hub skills current. They may not know that the agent edits skills by itself, so the lock has to say plainly what it stops and what it does not.

Two facts the copy must not blur:

- **The lock stops the agent, not the person.** The user's own edits (this app's editor, a text editor on the server) still work.
- **The update list is a check, not the update.** Checking is slow and only shows what is behind; updating is a separate action that changes files and restarts nothing.

## Shared kit (reuse, do not invent)

- Page chrome: `SettingsScaffold`; list: `GroupedListView`, `GroupedSection` (header, footer), `GroupedRow`, `GroupedSwitchRow`, `GroupedMetrics.of(context)`.
- Messages: the existing `GroupedRow` states and `StateMessage`; no new banner.
- Job progress: the existing `SkillJobSheet` and `SkillJobBar`; the update job is not a new presentation.
- Icons from `AppIcons`; status is a word plus an icon, never colour alone.
- Strings go in `lib/l10n/arb/app_en.arb` and `app_de.arb` under the skills area (`@@x-area-skills`).

## Screen: Skill detail (actions section)

Order: Enabled, then Locked, then Edit / Ask agent to delete or Uninstall.

- **Locked row.** `GroupedSwitchRow`, title "Locked", subtitle "The agent can no longer edit this skill. Your own edits still work." The row is offered for every source, since the lock guards the agent on any skill. The switch is disabled while a write is in flight.
- **Failure.** A snackbar with Hermes' own reason when it gave one, else "Could not change the lock on <name>". No dialog, no confirmation.
- **Older server.** A bare 404/405 on the lock route hides the lock row after the tap rolls back; the server's copy of the page predates locking.
- **Why under Enabled.** Both are switches that change how the agent treats the skill; the destructive and editing actions stay below them.

## Screen: Installed list

- The row subtitle becomes "<description> · <source> · Locked · used N times" when locked. It is a word, not a lock glyph, so it reads in a screen reader subtitle and in German without an icon-only cue.
- No new row controls: the switch still switches the skill on and off; the lock is changed on the detail page.

## Section: Hub skills (end of the Installed list, only with a hub and hub skills)

Job: "Tell me whether the skills I installed from the hub are behind, then let me update them."

| State        | Rows                                                                                                                                                 | Footer                                                                                 |
| ------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| Not checked  | "Check for updates" (Mac: "Hub skills" with a bordered "Check for Updates" button)                                                                   | "Updates the skills installed from the hub."                                           |
| Checking     | "Checking for updates…" with a leading spinner, disabled                                                                                             | same                                                                                   |
| Updates      | Section header "{count} updates available"; one row per skill (title name, subtitle "From <source>" when known, no chevron); action row "Update all" | "Updates the skills installed from the hub. Hermes applies the changes on the server." |
| Up to date   | "Up to date"; "Check again"                                                                                                                          | same                                                                                   |
| Failed       | "Could not check for updates" with Retry (the row opens the check again)                                                                             | "Updates the skills installed from the hub."                                           |
| Older server | only "Update all"                                                                                                                                    | same                                                                                   |

- "Update all" is disabled while any hub job runs; the existing job bar/sheet shows progress.
- A check is one explicit tap. It is not started when the page opens, because it fetches every source and can take a while.
- The list has no per-skill update: the server route updates every hub skill, so a per-skill button would lie.

## Copy

English (German in the ARB):

- "Locked"
- "The agent can no longer edit this skill. Your own edits still work."
- "Could not change the lock on {name}"
- "Locked" (list subtitle)
- "Check for updates", "Checking for updates…", "Could not check for updates", "Up to date", "Check again", "Update all"
- "{count, plural, =1{1 update available} other{{count} updates available}}"
- "From {source}"
- "Updates the skills installed from the hub. Hermes applies the changes on the server."

## Accessibility and platforms

- The lock is a standard `Switch.adaptive` through `GroupedSwitchRow`, with the row title as its label where the row has no separate tap target.
- Target sizes follow the shared rows (44 pt iOS, 48 dp Android, 28 pt Mac); nothing new to measure.
- The checking state is a disabled row with a spinner; a screen reader hears the title change, not an animation.
- German and largest text: the subtitle of the lock row wraps to two lines; "Update all" sits in a `GroupedRow`, so it wraps like other titles.
- Mac keeps its bordered button row for the check/update action; iOS and Material use plain rows. No new dialog, no bottom sheet.

## Recorded decisions in this implementation

- The check row and the update action share the existing `SkillUpdatesSection`; no new component was needed.
- "Up to date" and "Check again" are two rows rather than one tappable status row, so the state (not an action) is the row a screen reader reads first.
- The updates header is the count in words, not a badge, so it survives large text and German.
- The lock row is available for bundled and hub skills too: the lock is about agent edits, and those skills are exactly the ones the agent might otherwise rewrite.
