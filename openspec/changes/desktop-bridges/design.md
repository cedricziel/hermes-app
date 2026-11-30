# Design

## Platforms

macOS, Windows, Linux, iOS and Android.

- macOS gets the native window enumeration. The channel lives in `macos/Runner/` and needs no entitlement, Info.plist key or Xcode project change: `CGWindowListCopyWindowInfo` and `CGPreflightScreenCaptureAccess` are ordinary framework calls. The app never calls `CGRequestScreenCaptureAccess`.
- Windows and Linux answer `{error, platform}` in this change and need no native code. Their enumeration is a follow-up change.
- iOS and Android keep the `hermes_app` source, so the backend never offers the desktop toolset and never sends a bridge. No mobile code changes beyond the platform check.
- The watchOS companion relays through the phone and never opens a gateway session; it is unaffected.

## Where the pieces live

- `lib/src/api/session_source.dart` gains `desktopGatewaySessionSource = 'desktop'` and a `gatewaySessionSourceFor(TargetPlatform)` or equivalent that returns `desktop` on macOS, Windows and Linux and `hermes_app` on iOS and Android. The transport calls it where it builds `session.create`, `session.resume`, the branch and agent-work creates, and `BotModeChatRepository` calls it for a Bot Chat create. Tests override the platform the same way the existing platform tests do.
- `lib/src/platform_hint/platform_hint_repository.dart` takes the hint key (default: the same platform-aware source) and uses it in `state` and `write`; the prompt shows that key through `platformHintStoredAs` in `app_en.arb` and `app_de.arb`, with the key as a placeholder, instead of a hard-coded English line. This is the only way to replace Hermes' built-in desktop hint, which describes the Electron app and its `::preview` widgets.
- New `lib/src/desktop_bridges/`:
  - `window_below.dart`: the `MethodChannel('hermes_app/window_below')`, the `WindowSnapshot` model and `pickWindowBelow(...)`, a pure function over the front-to-back list, this process's pid and its bounds. Port of `apps/desktop/electron/window-below.ts` (`pickWindowBelow`): walk past every window of this process, then take the first other-process window whose bounds overlap ours; `frontmost` is the first other-process window in the list.
  - `desktop_bridges.dart`: the handler for the window-owned bridge methods, the `4404` decline, the unavailable results for panes this app does not have, and the `theme.apply` mode write.
- `lib/src/settings/theme_controller.dart` is called with `ThemeMode.values.asNameMap()[mode]`; no new persistence path.
- `lib/src/chat/gateway/`:
  - `registrableServerRequests` (or a parallel set) gains `window.read`, `theme.apply`, `theme.pick`, `terminal.read`, `preview.read`, `preview.act` and `tour`. `setup_beat` stays refused: this app never opens the desktop onboarding chat.
  - The transport declines any bridge whose session is not the one its registered handler says is shown, with `4404`. When no handler is registered at all, a delivered bridge is declined with `4404` rather than `-32601`: the gateway sends a session's requests only to clients attached to it, so receiving one means this client is attached. `4404` is the protocol's "no window here shows this chat" and lets another attached desktop answer.
  - `registerServerRequestHandler` stays the only registration path; the bot screen's `display.install.sudo` keeps working unchanged.
- `lib/src/chat/chat_screen.dart` registers the bridges when it mounts and unregisters when it disposes. The handler answers only while `_foreground && widget.visible && _routeVisible` and the app is unlocked, and only when `request.sessionId` is the runtime session of `_chat.selectedThread`. A conversation window and the quick panel run their own `ChatController` and transport but register no bridge handler, so a request they receive for their chat is declined with `4404`; the main window is the one window that answers. `HermesGatewayTransport` gains a small public lookup (`runtimeSessionOf(ChatThread)`) backed by its existing `_runtimeOf`; a `ChatController` getter exposes the selected thread's runtime id so the screen does not reach into the transport's map. The same gate that stops active polling when the shell is hidden or covered by a route is reused, so App Lock, a pushed page and a backgrounded app all decline.
- `macos/Runner/MainFlutterWindow.swift` (`WindowBelowBridge`): the channel implementation. Returns `{platform, selfPid, windows: [...], note?}`, or `{platform, error}`. Windows are on-screen, layer 0, non-empty bounds, front to back, with `app` (`kCGWindowOwnerName`), `title` (`kCGWindowName`, empty when Screen Recording is not preflight-granted), `bounds`, `id` (`kCGWindowNumber`) and `pid` (`kCGWindowOwnerPID`). Withheld titles carry `note: "Window titles need Screen Recording permission."`. Bounds come from `CGRectMakeWithDictionaryRepresentation`.

## Behaviour

`window.read` params are empty apart from `session_id`. The answer is `{value: jsonEncode(result)}` where `result` is:

```json
{
  "platform": "macos",
  "window": {
    "app": "...",
    "title": "...",
    "bounds": { "x": 0, "y": 0, "width": 0, "height": 0 },
    "id": 1,
    "pid": 2
  },
  "frontmost": { "app": "...", "title": "..." }
}
```

or `{platform, window: null, frontmost: null}` when nothing else is on screen, or `{error, platform}` when enumeration cannot run. `window` and `frontmost` are null-safe; the backend tolerates null (`WindowBelowResult`).

`theme.pick` answers `{cancelled: true}`, the pinned `ThemePickResult` shape for a dismissed card; a `value` string is not that schema and the backend drops it.

`theme.apply` params are `{accent?, mode?, layout?}`. Only `mode` in `light|dark|system` is applied. An `accent` or `layout` present, or a mode outside the three, answers `{value: jsonEncode({"success": false, "error": "..."})}` and changes nothing. A valid mode answers `{value: jsonEncode({"success": true, "mode": "<mode>"})}` after `ThemeController.setMode` returns.

The other bridges answer `{value: jsonEncode({"success": false, "error": "<what this app lacks>"})}` for a shown chat: terminal, in-app browser preview and tour. `theme.pick` answers `{cancelled: true}` (above). `setup_beat` remains an unhandled method and is refused with `-32601`; the app never runs Hermes' desktop onboarding chat.

## The platform hint

A desktop session's agent platform is `desktop`, and `agent.prompt_builder.platform_hint` resolves `platform_hints.desktop` over the built-in `PLATFORM_HINTS["desktop"]`. That built-in text says the chat renders `::preview` widgets, inline HTML frames and `data-hermes-send`, none of which this Flutter app renders. The app therefore manages its hint under the key its source resolves to: `platform_hints.desktop` on macOS, Windows and Linux, `platform_hints.hermes_app` on iOS and Android.

The offer is unchanged: the repository reads the key, the prompt asks before writing, names the key it will store, and the app writes `{replace: appPlatformHint}`. Declining leaves the entry alone, so the agent keeps the built-in desktop hint; the prompt says what the hint is for, and the user can accept.

The write re-reads the key first and skips an entry that is current or foreign, so a profile edited while the prompt was open is not overwritten with an older decision. The pinned config API has no conditional write or ETag, so an edit that lands between that read and the `PUT` can still be replaced; the window is one request wide and the alternative is a config API change outside this app. The offer does not retry such a race by itself.

`platform_hints.desktop` is profile-wide, not per client. A profile also used in Hermes Desktop or the web dashboard's HTML chat gets this app's text instead of the built-in widget guidance, because all three resolve the same key. That is the accepted tradeoff of this change: the alternative is leaving the model with a hint that promises widgets this app cannot draw. The hint's own text says "graphical chat, Markdown, MEDIA: files, no inline HTML previews or widgets", which is true for this app's chat surface; the Electron app and the web dashboard can draw widgets, so the loss is bounded to that capability and only on a profile shared with them.

## Window identity and the visibility recheck

`window.read` does not trust the answer it started with. The native bridge names the main window (`selfWindowId`) and answers only while it is visible, not minimized and on the active Space, so a conversation window of the same process, which may sit above it, cannot lend its geometry to the main chat. When the main window is not on screen the native answer is `{platform, error, code: "main_window_not_on_screen"}`; `WindowsUnavailable.code` carries that marker, and the bridge declines with `4404` on the code rather than the message, so a reworded `error` never turns a decline into a result error. The code is stripped from the payload the agent receives. `{error, platform}` is reserved for an enumeration that failed on a visible host.

The handler captures the shown state, awaits the native enumeration, then asks the same predicate again before it sends anything: still mounted, the same connection, still the selected runtime, still in front, unlocked and on the visible detail page. A change in that window is a `4404` decline, never a late answer with window metadata. `theme.apply` rechecks before it writes.

A reconnect replays a bridge the backend still holds open. The answer is kept per request id, but a window answer is released only through the current handler's `stillApplies` predicate, which runs the same shown check without enumerating again; the expiry generation captured when the answer was made is compared with the current one, so an expiry and recovery under the same owner does not release it. A declined predicate turns the replay into `4404` instead of resending metadata. The answer cache is bounded and drops an entry when its turn ends. A live bridge that arrives while a resume is in flight waits for the resume answer to bind the runtime, so the handler sees the session it holds rather than the previous one.

## The tool card

`read_window_below`'s result is a tool result like any other: Hermes echoes it in `tool.complete` and stores it with the transcript, and the generic card would paint the app names, titles and bounds. `ToolCallCard` chooses a `WindowToolBody` before the body registry when the call is `read_window_below` or a deferred `tool_call` whose inner name is `read_window_below` (the pinned backend's deferred desktop tools keep that outer name and the inner name in the arguments). The body is a fixed sentence and no data, for the live call and for a call read from history; the card's raw-arguments disclosure stays empty because the tool takes no arguments. A test builds the card from both `result` text and `resultData` and finds neither.

## The 4404 decline

The pinned gateway (`openrpc/HERMES_REF`, `a428f534`) declares window-owned bridges `preview.read`, `preview.act`, `terminal.read`, `window.read` and `tour`. It sends them to every client attached to the session and settles the tool as soon as every answering client declined with `4404`; a decline does not beat the owner while another client may still answer. The app therefore answers `4404` whenever it receives one of these for a session it holds open but is not showing, unlocked and in front. The backend turns a unanimous decline into its own "No Hermes Desktop window is showing this chat…" tool failure, so the agent stops at once.

`theme.apply` and `theme.pick` are not in that window-owned list in the pinned source (`server_requests.py` names the five above), so a window that shows the chat answers them directly. The pinned `resolve_response` still treats **any** `4404` response as the not-shown decline, whatever the method, so a `theme.apply` or `theme.pick` declined here enters the same unanimous-decline path and settles with the not-shown refusal once every answering client declined; no method-specific error is invented.

## Compatibility

- The session source is a free-form label on the pinned `session.create`; an older backend that does not know `desktop` still stores it and runs the chat. The toolset simply stays absent.
- A newer backend may add bridges. Any method outside the answered set keeps the current `-32601` refusal for a session in flight, so the agent fails fast rather than at a timeout.
- No dependency changes. No REST route. `openrpc/` is not regenerated by this change; the contract test table moves the affected methods from "refused" to "answered" with the reason.

## Invariants

- **Privacy:** the app sends window app names, titles, bounds and ids only in the bridge response for the requesting session. They are never written by the app to preferences, `AppEventLogger`, spans, breadcrumbs or crash reports, and never painted in the app. The backend itself echoes the result in `tool.complete` and stores it with the conversation; that is the server's transcript, not the app's state, and the tool card's fixed sentence keeps it out of the UI on every render. The app does not keep a window history and reads windows only to answer a bridge. The existing rule that breadcrumbs/logs hold fixed names, counts, flags and outcomes only is what the handler follows.
- **No permission prompt:** `CGPreflightScreenCaptureAccess` is read; the grant request is never called. Empty titles and a note are the answer when the permission is absent.
- **Auth and locking:** App Lock and a non-front app decline; the bridge never touches tokens or secure storage.
- **API layering:** no REST call is added. The gateway RPCs are the existing `/api/ws` transport.
- **Telemetry never breaks the app:** a failing span or log is swallowed like every other report.

## Observability

- Span `desktop.bridge` in the handler, attributes `bridge` (the emitted slug: `window.read`, `theme`, `terminal.read`, `preview`, `tour` or `other`), `outcome` (`answered`, `declined`, `unsupported`, `failed`), `platform` (a bounded `macos`, `windows`, `linux`, `ios`, `android` or `other`, from `defaultTargetPlatform`) and the connection's server attributes. It fits because the answer crosses a socket and, for windows, a native call.
- Log event `desktop.bridge` with `bridge`, `outcome` and the connection's existing `hermes.*` server attributes (the same as every event on that connection), for counting which bridges the agent actually uses; no window data.
- Breadcrumb: the app adds none of its own; the connection's `AppEventLogger` is the breadcrumb trail, so the same `desktop.bridge` event lands there with only `bridge` and `outcome`. The user does not take a step here; the agent does. No names, titles, bounds, ids, pids or chat ids in any signal.
