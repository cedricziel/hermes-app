# Proposal

## Why

Hermes' desktop app gets extra agent tools because its chat sessions run on the `desktop` surface: the agent can read the app's terminal and browser panes, change the theme, and ask which OS window sits behind the app. This app creates every session with the custom `hermes_app` source, so the backend never offers those tools and the app never sees the matching server-to-client requests. A user who wants Hermes to be aware of the desktop they are working in sees nothing of it here.

The valuable half of that surface for this client is window awareness: `read_window_below` answers "which app window is behind Pocketwing" from metadata the OS already exposes. The other bridges belong to UI this app does not have (an embedded terminal, an in-app browser preview, guided tours, onboarding beats), so the app answers them with a fast, explicit refusal instead of pretending.

## What Changes

- New chats created on macOS, Windows and Linux use the Hermes `desktop` session source, so the backend offers the `desktop_ui` toolset. iOS and Android keep `hermes_app`.
- The app answers `window.read` for the chat that is on screen, unlocked and in front, with the native window directly underneath the app (app name, title when the OS already grants Screen Recording, bounds, z-order id, platform), plus the frontmost other window. macOS enumerates natively; Windows and Linux answer the documented "cannot enumerate here" object for now.
- The app answers `theme.apply` with the requested light/dark/system mode through the existing Appearance setting. Accent and layout requests are refused with a clear error because this app has one palette and one layout.
- Every other bridge (`terminal.read`, `preview.read`, `preview.act`, `tour`) is answered at once with a structured "this app has no such pane" result, `theme.pick` with `{cancelled: true}`, and `setup_beat` stays refused with method-not-found, so the agent never waits out a bridge timeout for a pane this client does not have.
- The window bridge's answer is never painted in the tool card, live or from stored history: the card says only that the details went to the agent.
- The app's platform hint moves to the key of the source it uses: `platform_hints.desktop` on desktop platforms, `platform_hints.hermes_app` on mobile. This replaces Hermes' built-in desktop hint for that profile, which describes the official Electron app and its `::preview` widgets; the offer still asks first and names the key.
- A bridge request for a chat this window is not showing is declined with JSON-RPC error `4404` ("no window here shows this chat"), the protocol's way to let another attached desktop client answer; when every client declines, the backend settles the tool itself.

### Non-goals

- No embedded terminal pane, so no `terminal.read`, `close_terminal` behaviour beyond the documented refusal.
- No in-app browser preview, so no `preview.read`, `preview.act`, `drive_preview`, `annotate_preview` or preview events.
- No guided tours (`tour`), no onboarding beats (`setup_beat`) and no theme picker card (`theme.pick`).
- No computer use or terminal execution on the user's machine. Those tools run where the Hermes backend runs; a remote server cannot drive the client's OS through this protocol.
- No Windows or Linux window enumeration in this change; both answer the documented unavailable object. A follow-up change can fill them in.
- No new server route, RPC method or backend change.

## Capabilities

### New Capabilities

- `desktop-bridges`: the desktop session surface, the `window.read` bridge, the agent-set theme mode, the refusals for the bridges this client cannot serve, and their privacy rules.

### Modified Capabilities

- `chat`: `session.create` carries the platform's source (`desktop` on desktop platforms, `hermes_app` on mobile), and the server-to-client request contract answers the desktop bridges instead of refusing them all.
- `appearance`: the agent can set the light/dark/system mode through `theme.apply`, with the same persistence and the same failure behaviour as the Appearance dialog.
- `app-platform-hint`: the hint is read, offered and written under the key of the source the app uses, so the desktop surface's built-in hint is replaced by this app's own text.

## Impact

- `lib/src/api/session_source.dart`, the gateway transport's create and resume calls, and their tests.
- `lib/src/chat/gateway/`: a bridge handler registry for window-owned methods, the `4404` decline, the `window.read` result, and the theme handler.
- `lib/src/platform_hint/`: the hint repository and prompt use the platform's source key, so a desktop platform writes `platform_hints.desktop` and names it in the prompt.
- `lib/src/settings/theme_controller.dart`: the theme bridge writes through `setMode`.
- `macos/Runner/`: a method channel that enumerates on-screen windows front to back and names this app's own process. No entitlement or Xcode project change; macOS Screen Recording is read, never prompted.
- `openrpc/` contract table in `test/gateway/gateway_contract_test.dart`: the affected server requests move from "refused" to "answered".
- No dependency change. No new REST route. No stored data. Window titles and app names are sent only in the bridge result to the requesting session, never logged, traced, stored or put in a breadcrumb.
- **Tradeoff:** `platform_hints.desktop` belongs to the profile. A profile also used in Hermes Desktop or the web dashboard's HTML chat gets this app's hint instead of the built-in one, so those renderers lose their `::preview` widget guidance there. The app does not touch the key unless the user agrees to the existing hint prompt, and the prompt names it.
