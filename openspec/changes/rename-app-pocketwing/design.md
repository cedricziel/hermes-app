# Design

Platforms: iOS, Android, macOS, Windows, Linux and watchOS. No entitlement
changes.

## Names that stay

| Name | Why |
| --- | --- |
| `ProductName` "Hermes" in `windows/runner/Runner.rc` | `path_provider` and `flutter_secure_storage` build the data folder from `CompanyName` and `ProductName`. A rename would sign the user out and lose their settings. |
| `hermes://`, `hermes-share://`, bundle IDs, widget kinds, storage keys | Links, installed widgets and stored sessions depend on them. |
| `hermes-app` Linux package and `hermes_app` executable | A renamed package would install beside the old one instead of updating it. |

The profile hint changes its text, so the old text moves to
`earlierAppPlatformHints`. Profiles that hold it are offered the new one.

## Notice

No design canvas: the notice reuses styles that both places already have.

- About dialog: a `GroupedDialogNote` under the rows, as in the Notifications
  dialog.
- Server-setup screen: `bodySmall`, centred, last on the page under "Report a
  bug", so it does not push the address field or Connect down.
- The sign-in screen does not repeat it, because every user passes the setup
  screen first.

## The longer name at large text

"Pocketwing" is about half again as wide as "Hermes". Three places that held
the old name on one line at large text did not hold the new one. At the default
text size nothing changes.

- Sidebar header (chat and shell): the name scales down to fit its line.
- Settings rows without a value: the title wraps to a second line instead of
  being cut, so "About Pocketwing" shows whole.
- Lock screen: "Pocketwing is locked" is centred, with 24 at each side, so it
  can wrap.
