# Design record: a new profile that could not be made

Where a refusal from `POST /api/profiles` is shown, and why it moved out of the
snack bar.

## Design (written record, no canvas)

Claude Design was unavailable when this record was written (the owner's weekly
limit), and the change adds no new visual language: the surface is the existing
`AppAlertDialog` alert with its `scrollable` body, in the app's own chrome on
every platform. The decisions below are the spec for the change.

- **Who and why.** A person who picked New Profile and whose name the dashboard
  refused needs to read a sentence that can be a paragraph: Hermes names the
  directory it could not use, or quotes the line of a config that would not
  parse. A snack bar cut that off — on a 390 × 844 phone at 3× text size it ran
  past the bottom of the screen.
- **Surface.** A server refusal (the `detail` of a 4xx) opens `AppAlertDialog`
  with `scrollable: true`: the title "Could not create the profile", the
  server's sentence as the content, and one OK action. The alert's existing
  chrome puts the title and text in one scrolling region and keeps the action
  in view, which is what the longest reason needs.
- **The reason is shown whole.** Nothing truncates a structured refusal on the
  way in; only an untyped body (a proxy's page or a stray line) is cut at 300
  characters, since nothing guarantees its length.
- **The short wordings stay in the page.** Which status answered (a 5xx, or a
  4xx that carries no reason) and "Couldn't confirm the profile was created.
  Check the profile list." are shown in the app's error banner *inside* the
  page that asked (the Mac Profiles page, the pushed Profiles screen), with
  Dismiss and the list still usable; a successful create retires it. A snack
  bar was tried first and leaked through a queue, covered the page's own
  notice and followed the person onto another destination or a pushed route.
- **The shell's own notices** (a create started from the sidebar switcher) are
  the one snack bar left: the shell owns a messenger inside its own Scaffold,
  so a route pushed over it cannot carry one, and leaving or losing a
  destination clears it.
- **Never resent.** A create that got no answer is reported as unconfirmed and
  is not sent again, matching the lost-answer rule: the profile list is what
  tells the truth.
- **Dismissal.** One OK action, on the alert's platform default (Return on a
  Mac, the barrier where the platform allows it). Nothing is destructive, so
  there is no Cancel/default pairing to get right.
- **Where it is not shown.** If the screen that opened the dialog is gone when
  the answer lands, nothing is shown: a snack bar from a disposed screen appears
  over whatever replaced it.
- **Catalog.** `Dialogs and sheets / New profile / Refused` shows the alert with
  a real refusal; `macOS sidebar / MacProfilesView / Create failed, rows kept`
  shows the page's banner with its rows and Dismiss; `… / Refresh failed, rows
  kept` shows the refresh one.
- **A list that could not be refreshed.** Where the list is already on screen
  (the Mac Profiles page) a failed refresh keeps the rows it has and adds the
  app's own error banner above them — "Could not refresh the profiles." with
  Retry — instead of the empty state, which would throw the cached rows away.
  The banner is `AppBanner` with `AppBannerTone.error`, the building block for
  this, and its action is the standard Retry. It belongs to `MacProfilesView`
  (`refreshFailed`, `onRetry`), so the catalog shows it with the rows:
  `macOS sidebar / MacProfilesView / Refresh failed, rows kept`.

Copy added: "Could not create the profile" (dialog title) and "Dismiss" (the banner action), English and German;
"Couldn't confirm the profile was created. Check the profile list." and its
German. The existing "Could not create the profile: the server answered
{status}." stays, for the snack bar.

## Checked

- A 390 × 844 phone at 3× text size: the alert scrolls to the end of a reason
  longer than 300 characters, its last line sits inside the dialog, and no
  overflow is reported (`test/profile_create_failure_test.dart`).
- Return closes the alert on a Mac before any focus move (the OK action is the
  platform default and the dialog takes focus when it opens), same file.
- The catalog case renders in both themes and every platform the catalog builds
  (`flutter test test/widgetbook_test.dart -j 1 --name '^Dialogs and sheets / New profile '`).
- Not checked: a real device, and the claude.ai viewer (there is no canvas to
  view).
