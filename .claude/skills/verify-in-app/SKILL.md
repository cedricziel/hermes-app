---
name: verify-in-app
description: Use when a change to hermes-app should be checked in the running app before calling it done — UI, layout, connection/auth or API behaviour — or when asked to run the app, take a screenshot, or try it against a real Hermes Agent backend.
---

# Verify in the running app

Prove a change works by looking at the real app talking to a real, throwaway
Hermes Agent backend. Tests and `flutter analyze` come first; this is the
check that a screen actually looks and behaves right. For UI work this comes
after the widget is right in the Widgetbook catalog (`component-catalog`
skill), not instead of it.

Read the relevant feature scenarios in `scenarios/` alongside this procedure. Put verification steps for each feature in separate scenario files so independent changes do not edit the shared guide.

For session restoration and OIDC refresh failures, follow the
[auth session scenario](scenarios/auth-session.md).

Backend state, runner bookkeeping, logs, and screenshots are checkout-scoped.
Native macOS Debug storage is shared by worktrees using the same bundle ID.
`HERMES_HOME` and `HERMES_SERVER_URL` isolate the backend connection, not app
preferences, cached files, window restoration, or keychain entries.

Before launching, establish client isolation. Use a disposable macOS graphical
user session or VM containing no personal Hermes state, or a verified temporary
client namespace. Launching can sweep cached files; Change server and Sign out
clear credentials and trigger other cleanup. A separate worktree, build path,
or process is insufficient. A unique bundle ID alone does not isolate the
storage plugin's fixed keychain service.

For a temporary macOS UI fixture, review all client storage and routing first:
replace asynchronous preferences with an in-memory implementation before the
auxiliary-engine launch branch, inject an in-memory TokenStore, and use a
NoopShareInbox. Give the Debug app and its Debug extension unique bundle IDs,
remove ordinary URL schemes and Services from the temporary app plist, and
use a unique Handoff activity type with a disabled HandoffBridge. Confirm the
built plist and signing entitlements before launch; Debug must lack App Groups.
Use only synthetic backend data and credentials. Keep exact source/config
backups, stop the fixture before restoring them, and never hot restart after
restoration. These substitutions are verification-only and must not ship.
They do not establish isolation for mobile background entry points. On
2026-10-12 the temporary macOS fixture built successfully, and its built app
and extension identifiers, routing keys, and entitlements passed inspection.
The backend reported its fresh throwaway home. Native controls could not bind
the new bundle reliably and later stalled; no window-lifecycle result was
established. Memory storage excludes persistent preferences and keychain
integration from that check.

Existing checks recorded before this prerequisite verified an isolated backend;
native client-storage isolation was not verified. No user-data loss was observed.

## The loop

Serialize Flutter checks across worktrees that share an SDK. Run one test,
analysis, or native build process at a time and use `--concurrency=1` for
scoped test batches. Stop only the recorded process owned by an interrupted
verification run before handing the SDK to another worker.

Follow [automated checks](scenarios/automated-checks.md) before native
verification or publication when a change affects asynchronous ownership,
queued dispatch, or notifier retirement.

For Chats-first navigation, drafts and replies across Back, local profile
recipients, and profile avatars, follow
[the messenger Chats scenario](scenarios/messenger-chats.md).

For the Memory screen, its settings, proposals and the memory tool card, follow [the Memory scenario](scenarios/memory.md).

For the Tools screen, switching a toolset, setting up a provider key and reading `config.yaml` and `.env` back, follow [the Tools scenario](scenarios/tools.md).

For the Bot Screen (the agent's own Linux desktop), a macOS backend can never show one; follow the `verify-bot-screen` skill, which runs a throwaway Linux Hermes in a container.

1. `dart format . && flutter analyze && flutter test`. Fix before going on.
   Analyze and test print a long dependency-update block; read the last lines.
2. `scripts/dev-backend.sh start`. Prints `ready: <url>`; needs `hermes` on
   PATH. Run `command -v hermes` first: if it is missing, do the install in
   "Hermes Agent setup" below (about two minutes) before anything else. Don't
   conclude the backend can't be run. If Hermes reports another dashboard
   already running on this host, use the isolated-mode fallback below.
3. `scripts/dev-app.sh start`. Prints `app up against <url>` when the app is
   running, and the app window stays open. A cold first build takes minutes,
   a cached one under a minute. Closing the window leaves the app running; quit it with `dev-app.sh stop`.
4. `scripts/dev-app.sh screenshot` prints the path of a PNG under
   `.dart_tool/hermes-dev/shots/`; read that file.
5. Compare with what the change was meant to do. Wrong or unclear?
   Edit, `scripts/dev-app.sh reload` (or `restart` after state/initializer
   changes), screenshot again. `scripts/dev-app.sh logs` shows Flutter errors.
6. At most 3 rounds. Then stop and report what is still off.
7. Always finish with `scripts/dev-app.sh stop` and
   `scripts/dev-backend.sh stop`, including when something failed.

Report what you saw and where the screenshots are (they are not committed).
Say plainly what you could not check.

## Rules

- Never point the app or `hermes` at the real `~/.hermes`.
- Profile creation also writes command aliases to `Path.home() / ".local/bin"`.
  `HERMES_HOME` alone does not isolate those aliases. Before testing creation,
  redirect the backend process's `hermes_cli.profiles._get_wrapper_dir` to the
  throwaway directory in a verification-only launcher after runtime bootstrap,
  or use an isolated OS account. Confirm bootstrap did not re-exec and discard
  the redirection before creating the profile. Do not change production source
  or the user's home directory.
- Never run `hermes dashboard --stop`: it kills every Hermes web server on the
  machine, including other sessions' and the developer's.
- Never rely on the app's saved server address. Only the
  `HERMES_SERVER_URL` build flag (set by `dev-app.sh`) is safe in parallel.

### When another Hermes dashboard is already running

The normal `dev-backend.sh start` can exit with "Hermes dashboard already
running on this host" even though this checkout has its own `HERMES_HOME`.
Do not stop the other dashboard. Start this checkout's backend with
`--isolated` in a separate terminal; keep that terminal open:

```bash
mkdir -p .dart_tool/hermes-dev/home
HERMES_HOME="$PWD/.dart_tool/hermes-dev/home" \
  hermes dashboard --isolated --no-open --port 0
```

After it prints `HERMES_DASHBOARD_READY port=<port>`, register **that port**
for `dev-app.sh` from another terminal in the same checkout:

```bash
HERMES_TEST_PORT=55479 # replace with the port Hermes printed
printf '%s\n' "$HERMES_TEST_PORT" > .dart_tool/hermes-dev/port
lsof -tiTCP:"$HERMES_TEST_PORT" -sTCP:LISTEN | head -n1 > .dart_tool/hermes-dev/pid
scripts/dev-backend.sh status
```

For this no-auth loopback fallback, confirm `/api/status` reports this checkout's
`.dart_tool/hermes-dev/home` as `hermes_home` before launching the app. Authenticated
fixtures omit host paths; follow the process and namespace checks in
[automated checks](scenarios/automated-checks.md#prepare-the-native-run). Finish with the usual
`scripts/dev-app.sh stop` and `scripts/dev-backend.sh stop`; the latter kills
only the PID listening on the registered port. The `--isolated` fallback was
verified with Hermes on 2026-10-05. If Hermes's web UI assets are already
built, add `--skip-build` to the isolated command to avoid rebuilding them.

## What this can and can't show

- Buttons and tabs can be pressed by name, and clicks and keys can be sent
  (see "Driving the window" below). Test input in widget tests first and use
  this to confirm.
- Threads, profiles, skills, plugins, MCP servers and Kanban come from the
  real backend; a fresh home has none of them, so seed some (see below). Mock
  chat data (`lib/src/chat/mock_chat_data.dart`) is only a fallback when the
  app has no repository.
- A fresh backend home has no model keys, so no real replies, and the
  loopback dashboard needs no sign-in, so login isn't exercised.
  A no-auth connection can reach `ready` with `verifiedOwner == null`, so
  it cannot verify features that require a verified session owner. For those
  checks, use synthetic authenticated credentials and the real sign-in and
  `/api/auth/me` flow. Never inject an owner or relax ownership guards.
- Real replies without an API key: point the throwaway home at a local
  Ollama (see "A local model" below).

## Gotchas

- Hermes 0.21.4 runs one dashboard per machine: with another worktree's
  backend up, `dev-backend.sh start` exits with "Hermes dashboard already
  running on this host". Start it yourself with `--isolated`
  (`HERMES_HOME=$PWD/.dart_tool/hermes-dev/home hermes dashboard --no-open
--port 0 --isolated`), then write the port from the `HERMES_DASHBOARD_READY`
  log line to `.dart_tool/hermes-dev/port` and its listening pid to `pid`, so
  `dev-backend.sh url` and `dev-app.sh` find it.
- Chats without model calls: insert rows into the throwaway home's
  `state.db` (`sessions` with `title`, `started_at`, `last_activity_at`,
  `pinned`, `profile_name`; `messages` with `session_id`, `role`, `content`,
  `timestamp`). Search indexes them by trigger. A second profile
  (`POST /api/profiles {"name": "work"}`) has its own
  `profiles/<name>/state.db`, created on its first read.
- `ax press` takes the first element whose name contains the text, so "work"
  also matches a path with "worktrees" in it. Click by the frame `texts`
  prints instead; the frames are global screen points.
- The window moves between runs; read its position before converting
  screenshot pixels to clicks.
- macOS doesn't paint a covered window. `screenshot` brings the app forward
  for a moment and hands focus back; a hand-rolled capture of a background
  window shows a stale frame that makes a hot reload look like it did nothing.
- The macOS build rewrites tracked `ios/` and `macos/` Xcode/xcconfig files.
  Don't commit them: stage files by name, never
  `git add -A`, and `git restore` the tracked ones afterwards.
- In a detached command runner, `dev-app.sh start` may print `app up` but its
  background Flutter process may exit as the command session closes. Check
  the recorded Flutter PID with `kill -0 "$(cat .dart_tool/hermes-dev/flutter.pid)"`
  before driving it. If it exited,
  keep `flutter run -d macos --dart-define=HERMES_SERVER_URL=<throwaway URL>`
  attached to a terminal session during verification.
- Debug builds use bundle ID `com.cedricziel.hermesApp.dev`. Any macOS app
  extension needs a Debug ID that starts with it (`…dev.ShareExtension`), or
  the build fails with "not prefixed with the parent app's bundle identifier".
- Capturing needs Screen Recording permission for the terminal app. Without
  it `screencapture` fails with "could not create image from window" and no
  file appears. You can't grant it from the session, so use the fallback
  below rather than retrying.
- The first `screenshot` compiles `scripts/window-id.swift`, which can take
  about a minute. Run it with a generous timeout, not a short one.
- `flutter screenshot --type=skia` does not work here (Impeller), and there is
  no rasterizer type. Don't spend rounds on it.

## The quick panel (macOS)

- Record a shortcut in Settings… > Quick panel (the native recorder). Without
  UI access, write one into the dev app's container instead and restart the
  app fully (`dev-app.sh stop` then `start`; a hot restart does not re-read
  it): `defaults write ~/Library/Containers/com.cedricziel.hermesApp.dev/Data/Library/Preferences/com.cedricziel.hermesApp.dev.plist KeyboardShortcuts_quickPanel -string '{"carbonKeyCode":40,"carbonModifiers":6400}'`
  (⌃⌥⌘K). Delete the key when done; other worktrees share that container.
- Pressing the chord needs a real key press: `osascript` keystrokes need
  Accessibility for the terminal, and so does a synthetic key event. To
  exercise the panel without it, temporarily call `_pressed()` from a
  `Timer` in `QuickPanelShortcut.start` and watch `panel.*` reports in
  `dev-app.sh logs`. Don't commit that.
- A send from the panel without typing: temporarily call `_send('…')` at the
  end of `QuickPanelScreen._onShown`, then look for the session in the
  throwaway home: `sqlite3 .dart_tool/hermes-dev/home/state.db "select id,
source from sessions"` shows it with source `hermes_app`, and `messages`
  holds the prompt. The dashboard's REST routes need the page's session
  token, so `curl` answers 401. Don't commit the hack.
- Check it over another app and over a full-screen app: `lsappinfo front`
  must keep naming the other app while the panel is shown, and Escape must
  give that app the focus back.

## Driving the window

When `cua_repl` is available, use it for native UI actions and screenshots.
Bind the exact app path under this checkout's
`build/macos/Build/Products/Debug/Pocketwing.app`; the installed app can share its
name and bundle ID. Read the accessibility tree after each action before
reusing element indices. Check that the account row shows the throwaway
server URL before interacting.

If the terminal accessibility helper reports `NOT_TRUSTED`, use `cua_repl`
instead of changing system permissions. For hot reload after an attached
runner loses stdin, use `flutter attach -d macos --debug-url=<VM service URL>`
in a persistent terminal with the same `HERMES_SERVER_URL` build flag.

If native clicks move the pointer but leave the UI unchanged, raise the targeted
verification window with `performSecondaryAction(windowIndex, "Raise")` when
its accessibility tree exposes that action, then retry and inspect the state.
After a window moves or resizes, rebind it with `cua.getApp` before continuing
if accessible controls stop responding; do not reuse the old window binding.

Try the accessibility tree first: it presses buttons, tabs, list rows and
dialog actions by name, without moving the pointer or taking focus, so it
works while the user keeps using the machine. Fall back to the mouse and
keyboard below for text entry, drags and native dialogs.

### Through the accessibility tree

`scripts/ax.swift` reads and presses Flutter's semantics through the macOS
Accessibility API. It needs Accessibility permission for the terminal.

```bash
xcrun swiftc -O scripts/ax.swift -o .dart_tool/hermes-dev/ax   # once
A=.dart_tool/hermes-dev/ax
PID=$(pgrep -f "$PWD/build/macos/.*Pocketwing.app/Contents/MacOS" | head -1)
$A $PID wake              # always first
$A $PID texts             # what is on screen, with roles and frames
$A $PID press Kanban      # first pressable element whose name contains the text
screencapture -x -o -l "$($A $PID wid)" /tmp/shot.png
```

- Flutter builds its tree only after an accessibility client asks, and the
  content appears on a later request. Until then only the window frame and
  menus show up. `wake` asks until the content is there.
- A name can span lines ("Kanban", then "Tab 2 of 3"). `texts` prints line
  breaks as spaces, so press with one line of it.
- Hit-testing a point returns the whole window. Find elements by name.
- Setting a text field's value is accepted and ignored. Use `focus <n>` and
  then `type` (real key events, which bring the app forward), then `key 36`
  for Return.
- `screencapture -l <window id>` captured each change made this way while the
  window sat behind other apps. After a hot reload, use
  `dev-app.sh screenshot` instead (see Gotchas).
- `texts` doubles as an accessibility check: controls that read as
  `AXStaticText` or have no name are what VoiceOver users get too.
- The installed app has the same process name. Take the pid of your build,
  never the user's app, unless they asked for it.

### With the mouse and keyboard

Worked for the attach menu, the native file dialog, paste and a real drag and
drop. It needs Accessibility permission for the terminal, and it briefly
moves the real mouse pointer, so tell the user first if they are working.

- Screenshot pixels are twice the window's points, and the `screenshot`
  output is scaled again to 2000 px wide. Get the window origin and size in
  points with
  `osascript -e 'tell application "System Events" to tell process "<PRODUCT_NAME>" to get {position, size} of window 1'`
  and convert: `x = shot_x / (2000 / width)`, `y = origin_y + shot_y / (2000 / width)`.
- Keys: `osascript -e 'tell application "System Events" to keystroke "v" using {command down}'`.
  In the macOS open dialog, Cmd+Shift+G, type a path, Return, Return picks it.
- Clipboard: `osascript -e 'set the clipboard to (POSIX file "/tmp/x.txt")'`,
  `set the clipboard to "text"`, or
  `set the clipboard to (read (POSIX file "/tmp/x.png") as «class PNGf»)`.
- Mouse: System Events `click at` does nothing in a Flutter view. Post real
  events instead: compile a small program with `xcrun swiftc` that sends
  `CGEvent` mouse moved, down and up (and `leftMouseDragged` steps for a
  drag) with `.post(tap: .cghidEventTap)`, then restore the pointer with
  `CGWarpMouseCursorPosition`. For a drag, hold the button over the target
  for a second before releasing, so a screenshot can catch the drop hint.
- `screencapture -x out.png` captures the whole screen. It has worked without
  Screen Recording permission on some machines but failed on others with
  "could not create image from display" (2026-10-09); then use the VM-service
  dump below. Use it to find a Finder window to
  drag from (`open` a directory of throwaway files, or script Finder to
  place its window over an empty part of the app).
- Focus the app by pid, not by name: an installed Pocketwing app has the same
  process name, so `set frontmost of (first process whose name is "Pocketwing")`
  can raise the user's own window over yours and the clicks land in it. Take
  the pid from `pgrep -fl "<repo>/build/macos/.*Pocketwing.app"` and use
  `whose unix id is <pid>`. If clicks seem to do nothing, take a full-screen
  `screencapture -x` to see which window is on top.
- The `screenshot` command brings the app to the front and hands focus back,
  so key presses sent right after it can land in the wrong app. Send them
  after focusing the app (`set frontmost to true`).

## With no window (macOS)

Closing the last window leaves the app running with its Dock icon (the main
window is hidden, never closed); only Cmd-Q, Pocketwing > Quit or
`dev-app.sh stop` ends it. Check after a change to the lifecycle,
notification or schedule code:

- Close the window (Cmd-W or the red button) with a reply running: the
  process stays (`kill -0 "$(cat .dart_tool/hermes-dev/flutter.pid)"`), the
  Dock icon stays, and the reply's completion posts a notification.
- Add a cron job that fires within a minute, close the window, and wait: the
  run is announced within about 3 minutes. If App Nap delays the timer, the
  `beginActivity` hold in `AppDelegate.refreshWindowless` is not taking
  effect. That hold takes no sleep assertion, so `pmset -g assertions` does
  not list it; look at the App Nap column in Activity Monitor (View > Columns).
- Click the Dock icon, or tap a notification: the main window comes back with
  its earlier state.
- Cmd-Q with no window visible ends the process.
- A full-screen main window leaves full screen on close and leaves no empty Space.
- Open a conversation window, close the main window, then close the
  conversation window: the app still runs, and ⌘0 brings the main window
  back, after which a new conversation window still opens.

### The menu bar item

The item lives in the system menu bar, so only a capture of the whole screen
(`screencapture -x`, which needs Screen Recording permission) shows it; the
`dev-app.sh screenshot` window capture does not. Without that permission,
`CGWindowListCopyWindowInfo` does not list status items on macOS 26, so it
proves nothing either way. What does work: a temporary `NSLog` in
`MenuBarStatusItem.update` that prints `item.button?.window?.frame` about a
second after creation (a placed item has a non-zero height, about 33 pt, at
the top of the screen, and `isVisible` is true; read at once it is still
`{0,0}`). Remove it before committing. Check, with a reply running or an
approval waiting:

- The icon is `bubble.left` when idle, `ellipsis.bubble` while a reply runs
  and `exclamationmark.bubble` while an approval or question waits, dark on a
  light menu bar and light on a dark one.
- Open the menu: running replies, "Needs you" rows, then New Chat, Show Main
  Window and Quit Pocketwing. An approval is a submenu with its command and the
  choices the card offers; picking "Allow once" answers it and the card shows
  it answered.
- With the main window closed, picking a reply or New Chat brings the window
  back on that chat; Quit Pocketwing ends the process.
- Settings > Menu bar item off removes the item at once and keeps it off after
  a relaunch; closing the last window still leaves the app running.
- Signed out (or on the sign-in screen) the menu shows only New Chat, Show
  Main Window and Quit Pocketwing.

## The surface snapshot (iOS simulator)

The snapshot widgets and shortcuts read is one JSON string in the App Group.
Run the debug app in a simulator against `scripts/dev-backend.sh`, sign in,
then read it:

```bash
xcrun simctl spawn booted defaults read group.com.cedricziel.hermesApp hermes.surface.v1
```

Open a chat and let a reply finish: within a few seconds it is the first
`recentChats` entry. Background the app (home gesture) and the other profiles,
Kanban and schedules appear. Turn App Lock on in Settings and background again:
titles are empty and snippets gone, while counts and links stay. Sign out and
the key reads `signedIn: false` with empty lists. It must never hold a token,
the server address, or a command or question text.

## Spotlight (iOS simulator)

Run the debug app against `scripts/dev-backend.sh`, sign in and finish a reply
in a chat so the snapshot holds it. Turn "Show chats in Spotlight" on (account
menu, Spotlight), then swipe down on the home screen and search for the chat's
title: a Hermes result with the latest-message snippet appears. Tap it with the
app running and again after terminating it (`xcrun simctl terminate <udid>
com.cedricziel.hermesApp.dev`): both open that chat in its profile. Rename the
chat on the server and finish another reply: the result changes. Lock the
device (Device > Lock in Simulator, or Cmd-L) and search again: nothing from
Hermes is found. Turn App Lock on, switch Spotlight off, sign out: each
removes the results. Handoff must stay out of search.

## Home Screen widgets (iOS simulator)

The Recent chats, Needs you and Board widgets live in the `HermesLiveActivity`
extension and draw only the snapshot above. Install the debug app, long-press
the Home Screen, tap "+" and search "Pocketwing": add each widget in each size.
The gallery shows made-up content; the placed widget shows the snapshot, so
open a chat and let a reply finish, and it appears within a moment (the store
reloads every kind in `kSurfaceWidgetKinds` after each
write). Tap a chat row, the Needs you count and a failed job: each lands on its
chat or tab. Lock the device (Cmd-L) and look at the lock screen or StandBy
view: titles and snippets are redacted, counts stay. For App Lock turn it on,
background the app and look at the unlocked Home Screen: rows show grey bars
instead of titles, with ages, kinds and counts intact. Sign out
and every widget reads "Open Pocketwing to sign in". Reload failures and the daily
`widgets.installed` report show in the telemetry as `widgets.reload_failed` and
`widgets.installed`. A quick look without the simulator: the pure models run
with `swift test` in `ios/HermesSurfaceKit`.

Lock Screen and StandBy widgets share the extension: Needs you also offers
circular, rectangular and inline, and New Chat, Dictate (both circular and
small) and the medium Quick launch are widgets of their own. Lock the
simulator (Cmd-L), wake it, long-press the Lock Screen, tap Customize, then
the widget row under the clock, and search "Pocketwing". For StandBy, use a phone
simulator with the device lying sideways: in Settings > StandBy turn it on,
then rotate the simulator (Cmd-arrow) while it is locked; the small widgets
show there. Raise an approval and check the circular count and the rectangular
kind label, with the chat title hidden while locked and a grey bar with App
Lock on. A tap lands on the oldest request's chat, a new chat, and a new chat
with the microphone for Dictate. Signed out, each reads "Sign in".

## Background work (iOS simulator)

Code behind `withHeadlessHermes` (`lib/src/background/`) runs with no screen,
often in a second Flutter engine, so there is nothing to look at: read the
log. Start `scripts/dev-backend.sh`, build the app for the simulator
(`flutter build ios --simulator -d <udid>`), sign in once, then call the work
from a temporary debug-only hook (a second `FlutterEngine` running
`prepareBackgroundIsolate` and a `withHeadlessHermes` read of the profiles,
with `BackgroundPlugins.register(with:)` as its registrant) and read
`xcrun simctl spawn <udid> log stream --predicate 'process == "Runner"'`.
Check the run returns `HeadlessDone`, that tapping a notification afterwards
opens the app once (a plugin registered in both engines would handle it twice),
and that the app is still signed in. Remove the hook before committing. To
see a refresh, start the dev backend with a short token lifetime and wait it out.

### The periodic refresh

Start the dev backend, sign in, put the app in the background and start a
prompt that needs an approval (a scripted tool call, see below). Then, from the
Xcode debugger attached to the simulator app, simulate the task:

```
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.cedricziel.hermesApp.refresh"]
```

(the debug build's bundle id plus `.refresh`). One "Waiting for your approval"
notification appears for the chat and `hermes.surface.v1` lists the request
under `pending`; simulating the launch again posts nothing new. The task does
not run on macOS, and a simulator run says nothing about when iOS would run it
on a device (rarely, late, never after a force-quit or with Background App
Refresh off).

The same run announces replies and scheduled runs that happened while the app
was away. For a reply: send a prompt, send the app to the background before it
finishes (the pause is what remembers the chat in
`hermes.background.running.v1`), let the reply finish, simulate the launch, and
see a notification with the start of the reply (the session must be listed idle; a reply that is lost or stopped posts nothing). For a schedule:
make a cron job fail on the dev backend, simulate the launch (the first run
only records `hermes.schedules.baseline.v1`, so simulate it once before the job
runs), and see one "Failed" notification. Open the app afterwards: neither is
announced again, since a reply notification replaces the chat's earlier one and
the foreground check reads the same baseline. With Spotlight switched on, the
launch also refreshes the index.

### Replying to a notification (iOS simulator, macOS)

The Reply button of a finished reply's notification (`hermes.action.reply-chat`)
needs a Mac with Xcode; nothing here runs on Linux. Start
`scripts/dev-backend.sh` with the scripted loopback model (no provider), build
for the simulator (`flutter build ios --simulator -d <udid>`), sign in, allow
notifications, send a prompt and send the app to the background before it
finishes. Let the reply finish, run the periodic refresh (above) so the
"Reply ready" notification appears, then expand it: it has Reply. Type text,
tap Send, and:

- with the app in the background, then **killed** (swipe it away, or
  `xcrun simctl terminate <udid> <bundle id>`; the reply notification stays),
  repeat. The text must reach the chat exactly once (open it and count the
  user rows), and the answer arrives as a notification after the next refresh
  and in the chat;
- stop the backend (`scripts/dev-backend.sh stop`) and reply: "Reply not sent.
  Open Pocketwing to try again." appears; tap it and the text is in the composer,
  unsent. Kill the backend while the prompt is in flight instead and expect
  "Couldn't confirm your reply was sent." and no text kept;
- turn App Lock on: the Reply notifications are withdrawn and new replies post
  without the action; a stale one answers "Open Pocketwing to reply." under
  "Hermes". Sign out: they are withdrawn too;
- on macOS repeat with the app running, hidden and not running (a cold launch
  must handle the reply once and not open the chat).

Read `xcrun simctl spawn <udid> log stream --predicate 'process == "Runner"'`
for a second send. Never type text you mind seeing: the kept text is in the
notification's payload. Restore the `ios/` and `macos/` Xcode files the build
rewrites and stage files by name.

## When the screenshot can't be taken

To set up state the screen needs (a second profile, say), use the CLI against
the backend's own home, e.g. `HERMES_HOME="$PWD/.dart_tool/hermes-dev/home"
hermes profile create work`: the REST routes answer 401 without the session
token from the dashboard page.

Without Screen Recording (and Accessibility) permission, the running app can
still be inspected through its Dart VM service: `dev-app.sh logs` prints the
`ws://127.0.0.1:<port>/<token>=/ws` address. Over that socket, `getVM` gives
the isolate id and `ext.flutter.debugDumpApp` returns the live widget tree as
text: grep it for keys and `Text("…")` to see what a screen shows. An
`IconButton(… disabled, disabled …)` there means hover and long-press are
unset, not that the button is disabled. The semantics dump is empty unless a
screen reader is on.

Render the real screen in a throwaway widget test and look at the PNG. Load
Roboto and MaterialIcons from the Flutter SDK
(`<flutter>/bin/cache/artifacts/material_fonts/`) with a `FontLoader`, wrap
the app in a `RepaintBoundary`, and write `boundary.toImage(pixelRatio: 1.5)`
to `/tmp` inside `tester.runAsync`. Drive it with `FakeHermesServer` and the
fixtures in `test/support/`. It shows layout, overflow, clipping and light or
dark themes; it does not prove the running app, so still start the app and read
`scripts/dev-app.sh logs`. Monospace text and the app bar title render as grey
boxes because those fonts aren't loaded; that is the test, not the app. Delete
the test file before committing.

Seeded data helps: an empty backend hides most of what a data screen does.
Get the session token from the page and call the routes directly:

```bash
URL=$(scripts/dev-backend.sh url)
TOK=$(curl -s $URL/ | grep -o '__HERMES_SESSION_TOKEN__="[^"]*"' | cut -d'"' -f2)
curl -s -X POST $URL/api/plugins/kanban/tasks -H "X-Hermes-Session-Token: $TOK" \
  -H 'content-type: application/json' -d '{"title":"Try it","triage":true}'
```

MCP servers: `POST /api/mcp/servers` (`{"name","url"}` or `{"name","command","args","env"}`, add
`"auth":"oauth"`) seeds the list; a test of an `auth: oauth` server without a token answers
`ok:false` with Hermes' "no cached tokens found" wording, a bogus URL answers "All connection
attempts failed". For a passing test, serve a tiny JSON-only MCP endpoint (see `_serveMinimalMcp` in
`test/real_backend_contract_test.dart`) on the loopback and point a server at it.

Custom MCP servers: `GET /api/config` returns `mcp_servers` with `${VAR}` references expanded (a bearer token added
through `POST` shows in plain text there), and `GET /api/config/raw` returns the YAML as stored, where the
`${MCP_<NAME>_API_KEY}` reference stays. `PUT /api/mcp/servers` with the expanded values unchanged keeps the reference.
Seed a harmless command server with `{"name":"x","command":"true"}`; nothing starts it.

MCP catalog and sign-in: `GET /api/mcp/catalog` lists about 65 approved entries; `POST /api/mcp/catalog/install`
with `{"name":"context7","enable":true}` installs one that needs no credential and no build (config write
only). Every entry but `n8n` is a remote URL, so nothing is built. To see the sign-in waiting screen without
the internet, serve the loopback OAuth provider `_serveMinimalOAuthProvider` in
`test/real_backend_contract_test.dart` (a 401 on `/mcp` pointing at its metadata, plus dynamic client
registration; the same few lines in Python work) and add a server with `"auth":"oauth"` at its URL:
`POST /api/mcp/servers/{name}/auth` then answers a real `authorization_url`. Nothing can approve at that
provider, so the flow ends by Cancel or after Hermes' five minute timeout. A cancelled flow keeps the server's
"already in progress" slot for a moment until Hermes' worker ends, so an immediate second start answers 409.

Memory: the built-in files are `$HERMES_HOME/memories/USER.md` (About you) and `MEMORY.md` (Agent notes), entries
joined by `"\n§\n"`; write them under `.dart_tool/hermes-dev/home` and the learning graph lists them. Limits are
`memory.user_char_limit` (1375) and `memory.memory_char_limit` (2200) in the config. A file near its limit shows
the warning bar; the memory tool's usage report after a save in a chat is the number to compare with.

Screens behind a tap: press your way there with `scripts/ax.swift` (see
"Through the accessibility tree"). If the control has no name, add a
temporary change that opens the screen (a post-frame callback calling the `_open…` method) or
selects a row and runs the action in `initState`, `dev-app.sh restart` (hot reload keeps `State`),
screenshot, then revert it. Check a diff before committing so none of it ships.

The Kanban tab appears only because the backend lists the bundled `kanban`
plugin (`GET /api/dashboard/plugins`); nothing needs enabling.

## Messages from Hermes

A delivery needs the messenger plugin, which lives on the branch `origin/feat/hermes-app-messenger`
(`git worktree add <scratch> origin/feat/hermes-app-messenger`; once it is merged it is
`plugins/hermes-app` in this checkout). Enable it in the backend's throwaway home before
`scripts/dev-backend.sh start`:

```bash
H="$PWD/.dart_tool/hermes-dev/home"
mkdir -p "$H/plugins" && cp -R <scratch>/plugins/hermes-app "$H/plugins/"
# config.yaml: platforms.hermes_app with enabled: true and the inbox home channel
HERMES_HOME="$H" hermes plugins enable hermes-app
scripts/dev-backend.sh start
HERMES_HOME="$H" hermes send --to hermes_app:inbox --file msg.txt
```

The row appears in `GET /api/sessions?source=hermes_app` with an id starting `hermes-app-`, `message_count` 1 and
`last_read_at` 0 (`unread: true`). In the app, the next minute's look posts the notification; a tap opens the
chat and marks it read (`unread` false in the list). A background run needs the app suspended on a phone
build; see "Background work".

## The watch app

The watch app relays requests through WatchConnectivity to the phone. Follow
[the watch verification procedure](../../../.agents/skills/verify-watch/SKILL.md)
for isolation, the 13 behavior cases, and evidence recording.

For the current watch quality series, do not launch simulators or run local
native builds or tests unless the user later authorizes them. Run one focused
headless Flutter check at a time with `--concurrency=2`; use cloud CI for native
compilation and tests. Native layout, VoiceOver, gestures, microphone lifecycle,
and paired-device delivery remain unverified. A build does not establish those
outcomes.

## Live Activities

The macOS loop never shows them; they exist only on iOS. On an iPhone 17 Pro
simulator:

- A temporary `integration_test/` file that builds `LiveActivities` on
  `PluginLiveActivityService` and calls `begin`/`onEvent` drives the real
  ActivityKit without a backend: `flutter test integration_test/<file> -d
<udid>`. Delete the file afterwards.
- `xcrun simctl io <udid> screenshot` does not capture the Dynamic Island,
  and the simulator can't be locked. Check the outcome in the unified log
  instead: `xcrun simctl spawn <udid> log show --last 5m --predicate
'process == "HermesLiveActivity" OR (process == "Runner" AND eventMessage
CONTAINS "activity")'`. "Updating activity ... to state: active" is an
  update, "Ending activity" an end, and WidgetKit's "Batch end ... success"
  from `HermesLiveActivity` a render. `Live Activity call failed` from Dart
  means a plugin call threw.
- Sending the app to the background (`xcrun simctl launch <udid>
com.apple.Preferences`) suspends it within seconds, so Dart timers stop;
  `xcrun simctl launch <udid> com.cedricziel.hermesApp` resumes it.

## Sign-in against a real server

The loopback backend skips sign-in. To exercise it, run `flutter run -d macos
--dart-define=HERMES_SERVER_URL=<gated server>` (the App Review demo server
works; its credentials are in the `hermes-demo` app config on hive).

- macOS first shows a system consent prompt ("… möchte zum Anmelden …
  verwenden"). It is not in the app's accessibility tree, and Return only
  works while it has focus: click "Fortfahren" with a real `CGEvent` click.
- The sign-in page then opens in a Safari window (Safari's pid, not the
  app's). Fill it with `ax <safari pid> focus 0|1` and `type`, press Escape
  after each field to close the password manager's popup, then
  `press "SIGN IN"`. Never press Return there: 1Password's "Save login?"
  sheet can take it.
- A local debug build is signed ad hoc, which the data protection keychain
  refuses (`-34018`, "A required entitlement is not present"). Debug builds
  therefore keep the token in the login keychain (`TokenStore.defaultStorage`).
  If a sign-in ends with "Signed in, but this device could not save the
  sign-in.", the keychain write failed.
- Sign out at the end (account row, then "Sign out") so the demo token does
  not stay in the login keychain.

## File checkpoints and context

For the Activity panel's checkpoint and context rows. Only the throwaway dev
backend (`scripts/dev-backend.sh`): never the real `~/.hermes`, and never
`hermes dashboard --stop`. A restore writes real files and a compress calls a
helper model, so the chat's folder is a throwaway and the model scripted or
local; never a real project. The backend half is run by
`test/real_backend_contract_test.dart` (group "file checkpoints and context on
a scripted model"); the app half has not been driven by hand.

- Checkpoints are off by default (`checkpoints.enabled: false`); with them off
  `rollback.list` answers `enabled:false`. Verified: start the backend with
  `HERMES_TUI_CHECKPOINTS=1` in its environment (`HERMES_TUI_CHECKPOINTS=1
scripts/dev-backend.sh start`; the variable wins over the config). Setting
  `checkpoints.enabled: true` in the throwaway home's `config.yaml` is the
  documented alternative and was not tried. To run the contract group:
  `HERMES_DEV_CHECKPOINTS=1 HERMES_DEV_HOME=<home> HERMES_DEV_URL=<url> flutter
test test/real_backend_contract_test.dart --plain-name 'file checkpoints and
context'`, against a fresh backend each time (the container test leaves the
  process on a docker terminal backend).
- Use the **default** profile. A chat of another profile writes its
  checkpoints into that profile's folder but the list reads the server's own
  home, so it always looks empty.
- Checkpoints come at most once per folder per model step, before a
  `write_file`, `patch` or destructive `terminal` command, so a turn with two
  edit steps leaves two. Hermes refuses to overwrite or patch a file the chat
  has not read first, so a scripted edit turn reads the file in an earlier
  step (the contract test does).
- With checkpoints off an edited chat lists nothing and a restore answers
  "No checkpoints exist for this directory"; a server before `rollback.*`
  draws neither row (design notes, not run: needs an older Hermes).

## A chat's folder: projects, repos and a locked root

Checked against Hermes `d923a5eb`. In the dev backend's own `HERMES_HOME`
(never the real one), a project and a repo for the folder picker:

```bash
H="$PWD/.dart_tool/hermes-dev/home"; D=$(mktemp -d); mkdir -p "$D/app" "$D/docs" && git -C "$D/app" init -q
printf 'desktop:\n  repo_scan_roots:\n    - %s\n' "$D" >> "$H/config.yaml"
HERMES_HOME="$H" HOME="$H/../userhome" hermes project create "Demo" "$D/app" "$D/docs"
```

`GET /api/chat/workspaces?profile=default&scan=1` then lists the project (two
folders, the first primary) and `$D/app` as a scanned repo; without `scan=1`
the repo only shows once a chat has run in it. A project can also be made over
the gateway (`projects.create`, `projects.delete`), as the contract test does.

For the locked case start the backend with `HERMES_DASHBOARD_FILES_ROOT=$D`
in its environment (`scripts/dev-backend.sh` passes it on): every `/api/fs/*`
route except `default-cwd` and `git-root` answers 403 "Path is outside the
managed read boundary" outside it, a secret name inside it too, and the
dashboard's launch folder is outside, so the first list of a chat with no
folder is that 403. The contract tests read `HERMES_DEV_FILES_ROOT` (the same
folder) and `HERMES_DEV_HOME` (the state folder, for the live-database 409).

## Scripted tool calls

Tool-call rendering (cards, groups, approvals inside a call, diffs, stop)
needs a model that calls tools. `scripts/fake_tool_model.py` is one: a
scripted OpenAI-compatible endpoint (its docstring lists the turns). Write
this home config before `dev-backend.sh start`, run the script, and send any
prompt; "slow" in the prompt runs `sleep 60` for trying Stop.

```yaml
model:
  default: "fake-tools"
  provider: "custom"
  base_url: "http://127.0.0.1:18555/v1"
  api_key: "fake"
  context_length: 131072
```

- Its commands run on this machine: keep `SANDBOX` (default
  `/tmp/hermes-verify`) a throwaway directory holding `backup.timer` with an
  `OnCalendar=*-*-* 02:00` line and a `sandbox/` folder.
- Hermes holds `chmod -R 777` for approval only for a client that sent
  `client.capabilities` with `server_requests: true`, as the app does. A bare
  websocket script without it sees the command blocked instead.
- Hermes runs some agent-level tools (`todo_list`) without `tool.start` or
  `tool.complete`: only `tool.generating` arrives.
- To see a memory write waiting for approval, add `memory:\n  write_approval: true` to the home's `config.yaml`; the model then has to
  call the `memory` tool (`fake_tool_model.py` has no such turn yet), and `tool.complete` for a
  successful call only arrives while the profile's tool progress display is
  not off. Approve or Reject on the card runs `/memory approve|reject <id>`.

## The desktop window bridge (macOS only)

A chat created by the app on macOS, Windows or Linux uses the `desktop` session
source, so Hermes offers the `desktop_ui` tools. The only one this app serves
with real data is `read_window_below`, and its channel exists on macOS only.

- Use the macOS loop above with `scripts/fake_tool_model.py` set up as in
  "Scripted tool calls"; send a prompt containing "window" and the model calls
  `read_window_below`.
- Keep the chat open and the app in front. The tool card must show the fixed
  sentence ("Window details are sent to the agent and are not shown in this
  chat."), never the app names, titles or bounds; read the `{window,
  frontmost, platform}` payload at the throwaway agent endpoint if you need to
  confirm it. With the chat closed, App Lock on, another chat selected, or a
  profile switch still loading, the app declines with `4404` and the tool
  answers "No Hermes Desktop window is showing this chat …".
- In System Settings > Privacy & Security > Screen Recording, leave Pocketwing
  ungranted first: the answer has empty `title` values and a `note`, and no
  permission dialog opens. Grant it, relaunch, and titles appear.
- The Linux Xvfb loop cannot show this: there is no native channel there and
  the app answers `{error, platform}`. That path is worth one run to see the
  message the model gets, not a substitute for the macOS check.

## On Linux (cloud containers)

The macOS loop above does not run here; build the Linux app and drive it under
Xvfb instead.

For certifying a change before a PR, use the `verify` skill
(`scripts/verify.sh`): it does all of the below in one command, isolated and
cleaned up. The notes here are for driving the window by hand.

- Packages: `libgtk-3-dev libsecret-1-dev libjsoncpp-dev` (as CI), plus
  `xdotool gnome-keyring dbus-x11 lsof` and ImageMagick's `import`.
- Dart does not read `SSL_CERT_FILE`; behind a TLS-intercepting proxy
  `pub get` hangs retrying until the proxy's CA is in
  `/etc/ssl/certs/ca-certificates.crt`.
- If codeload.github.com is refused, `git archive` the pinned `HERMES_REF`
  from a clone into `$DIR` instead of the tarball in "Hermes Agent setup".
- `flutter build linux --debug --dart-define=HERMES_SERVER_URL=http://127.0.0.1:$PORT`
  with `HERMES_DEV_PORT=$PORT scripts/dev-backend.sh start`, so the URL is
  known before the build.
- `export DISPLAY=:99` in the shell first: the app, `xdotool` and `import`
  all need it.
- Run it with `Xvfb :99 -screen 0 1400x900x24 &`, then, under
  `dbus-run-session`, unlock a keyring (`echo -n x | gnome-keyring-daemon
--unlock --components=secrets`) and start
  `build/linux/x64/debug/bundle/hermes_app`. Without a
  system bus the `dbus` package logs an unhandled `SocketException` at start;
  the app works regardless.
- Drive with `xdotool mousemove X Y click 1`, `xdotool type`, `xdotool key
Return`; screenshot with `import -window root -crop 1280x720+0+0 out.png`
  (the window opens at 1280x720 at the origin).
- Never `pkill -f` a pattern that appears in your own command line: it kills
  the shell running it. Kill by `pgrep -x hermes_app` and the like.

## A local model

For replies, model switching or anything that needs a turn to run, give the
backend a local Ollama model. `ollama list` shows what is pulled; `qwen3:0.6b`
and `qwen3:1.7b` are small and give two models to switch between. For a
throwaway backend, write its external home `config.yaml` before starting
the backend. In a multi-profile fixture, configure the profile that will own
the reply in `<fixture-home>/profiles/<profile>/config.yaml` as well; secondary
profiles do not inherit the launch profile's model configuration.

```yaml
model:
  default: "qwen3:1.7b"
  provider: "custom"
  base_url: "http://127.0.0.1:11434/v1"
  api_key: "ollama"
  ollama_num_ctx: 65536
```

- Hermes refuses a model whose context is under 64K ("has a context window
  of 40,960 tokens"). `ollama_num_ctx` lifts it; without it every turn fails.
- `provider: "custom"` with `base_url` (the unnamed form Hermes documents)
  also works, and is the case to test for provider handling: its slug is
  `custom`, and `/model <m> --provider custom` is refused without `--session`.
- `ollama ps` after a turn shows which model actually answered.
- The backend inherits this shell's environment, so providers with keys or
  tokens here (Anthropic, Copilot) show as signed in. Pick only the local
  models, or a turn is billed to a real account.
- To drive the chat without the UI, speak the gateway's JSON-RPC directly
  from the Hermes venv's Python (`websockets` is installed):
  `ws://<host>/api/ws?token=<session token>`, then `session.create`,
  `prompt.submit`, and read `event` messages until `message.complete`.

## A server with no model provider

The first-run flow (welcome card "Connect a model to start chatting", the
composer's "Set up a model", Model providers) needs a backend whose profile has
no usable model. This was written from the scripts and the specs without a
`hermes` on the machine, so every step marked "unverified" is still to be
confirmed on a real backend (task 7.1 of `openspec/changes/provider-setup`).

- `scripts/dev-backend.sh` has no switch for it and needs none: a first
  `start` runs `hermes dashboard --isolated` on an empty `.dart_tool/hermes-dev/home`
  with no `config.yaml`, which should be a profile with no provider (unverified). Delete that
  directory (`stop` first) to get back to it after you connected something.
  Do not write the "A local model" or "Scripted tool calls" config.
- The backend inherits this shell's environment, so a provider key in it
  (`OPENROUTER_API_KEY`, `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, a Copilot or
  Nous token) makes the profile look connected and the card never shows. Start
  it with those variables removed: `env -u OPENROUTER_API_KEY -u ANTHROPIC_API_KEY
-u OPENAI_API_KEY scripts/dev-backend.sh start` (unverified; `GET
/api/model/options` answering `providers: []` and `provider: ""` is the check).
- "Reconnect" needs a default model whose provider has no key: write
  `model: {default: "<model>", provider: "openrouter"}` to the home's
  `config.yaml` and start without `OPENROUTER_API_KEY`. The chat's options then
  carry `provider: "openrouter"` and no row for it (unverified).
- "Hermes is loading your models" shows only while a connected provider lists
  no models yet; it is a timing window, not something to stage. The workflow
  test drives it with `FakeProviderBackend.modelsWarm = false`.
- Without an account, a key is checked by Hermes against the provider, so use
  the path that needs none: Model providers, Custom endpoint, address
  `http://127.0.0.1:18555/v1` with `scripts/fake_tool_model.py` running (it
  answers `/v1/models`, so "models found" shows), then make it the default
  (unverified). A made-up key (`test-key-not-real`) for a hosted provider
  makes Hermes call that provider to check it, so only use it on a machine
  that may reach the internet; what Hermes answers is not recorded yet.
- A sign-in (ChatGPT or Codex, Nous Portal) contacts the provider's portal for
  its code, which an offline or sandboxed backend cannot do: the sheet then
  shows "Couldn't start the sign-in" with "Try again", which is the one
  sign-in state to see against a real backend without an account. Approved,
  declined, expired and failed are driven in
  `test/workflows/providers_workflow_test.dart` and
  `test/workflows/provider_first_run_workflow_test.dart` with
  `FakeProviderBackend.pollAnswer`; nothing here can approve at a real portal.
- After any of these, `GET /api/model/options?profile=<name>` and
  `GET /api/env?profile=<name>` show what was saved (key previews are
  `«redacted:abcd...wxyz»`; the full key never comes back). Never paste a real key
  into the app on a machine whose screenshots or logs leave it.

## A reply across a dropped socket

Check the reconnect path by cutting the app's websocket mid-reply while the
backend keeps running: the server goes on with the turn and the app has to pick
it up again. Needs a model that streams for a few seconds (see "A local model",
or the scripted one under "Scripted tool calls" with "slow" in the prompt) and
`socat`.

1. Put a forwarding proxy in front of the throwaway backend and run the app
   against the proxy, not the backend (`dev-app.sh` always uses the backend's
   own address, so start the app by hand as in "Sign-in against a real
   server"):

   ```bash
   BACKEND=$(scripts/dev-backend.sh url | sed 's|.*://||')
   socat TCP-LISTEN:18777,fork,reuseaddr TCP:$BACKEND &
   echo $! > .dart_tool/hermes-dev/proxy.pid
   flutter run -d macos --dart-define=HERMES_SERVER_URL=http://127.0.0.1:18777
   ```

2. Send a prompt that makes a long reply, such as "Count from 1 to 60, one
   number per line", and wait for the first lines to stream.
3. Drop the connections, not the server. From a second terminal (`flutter run`
   holds the first), `kill $(pgrep -P "$(cat .dart_tool/hermes-dev/proxy.pid)")`
   ends every connection the proxy holds (each `socat` child is one) and leaves the
   listener, so the app can reconnect through it. Never kill the backend or run
   `hermes dashboard --stop`.
4. The reply must finish on its own. Screenshot it: it completes once, with no
   duplicated or missing lines and no second bubble, and the thread is not
   marked failed, and the `flutter run` console shows no uncaught errors.
5. Repeat once between turns, with the reply already finished: nothing should
   appear or repeat.
6. Stop the proxy (`kill "$(cat .dart_tool/hermes-dev/proxy.pid)"`) with the app and the backend.

If a drop loses or repeats text, reproduce it first in
`test/gateway/transport_reconnect_test.dart`, which drives the same path with a
fake gateway.

## Exported telemetry

To check spans and logs the app exports, give it a loopback collector. Plain
http is allowed only for loopback hosts, and the exporter sends OTLP as JSON,
so a small Python server that writes each POST body to a file is enough
(listen on `127.0.0.1`, answer `200 {}`, one file per request under the
scratchpad). Run it in the background, then:

```bash
HERMES_DEV_DART_DEFINES="OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4399" \
  scripts/dev-app.sh start
```

Exports arrive batched within a few seconds, at `/v1/logs` and `/v1/traces`.
Read attributes from `resourceLogs[].scopeLogs[].logRecords[].attributes` and
`resourceSpans[].scopeSpans[].spans[].attributes`; int values come as
strings (`intValue: "49"`), as protobuf JSON encodes them. Exports sent
before the collector was up are lost, so start it first, or
`scripts/dev-app.sh restart` after. Stop the collector with the app.

## Hermes Agent setup

`hermes` must be on PATH. The currently pinned backend requires Python 3.14
for its runtime dependencies; use `python3.14` or `uv` with that version.
The recipe below uses `venv` and `pip`. It builds the revision resolved from
`openrpc/HERMES_REF` into a cache directory that
survives between sessions, and leaves your real `~/.hermes` alone. Needs Node
and network access.

```bash
REF=$(python3 -I scripts/hermes_contracts.py resolve)
DIR="$HOME/.cache/hermes-agent/${REF:0:7}"
if [ ! -x "$DIR/.venv/bin/hermes" ]; then
  mkdir -p "$DIR" && curl -fsSL --retry 3 "https://codeload.github.com/NousResearch/hermes-agent/tar.gz/$REF" \
    | tar xz -C "$DIR" --strip-components=1
  (cd "$DIR" && npm ci --workspace web --include=dev --no-audit --no-fund && npm run build --workspace web)
  python3.14 -m venv "$DIR/.venv" && "$DIR/.venv/bin/pip" install -q -e "${DIR}[mcp]"
fi
export PATH="$DIR/.venv/bin:$PATH" HERMES_WEB_DIST="$DIR/hermes_cli/web_dist"
scripts/dev-backend.sh start
```

Run all of it in one shell: the two `export`s must be set when
`dev-backend.sh` and `dev-app.sh` run, and they do not carry over to the next
Bash call. Once `$DIR` exists, only the `DIR=` and `export` lines are needed.

- The web build matters: the dashboard page carries the session token the app
  and the contract test read, and it is not in the source tree. Without
  `HERMES_WEB_DIST` the backend has no page.
- `[mcp]` lets the dashboard test MCP servers. In zsh write `"${DIR}[mcp]"`;
  `"$DIR[mcp]"` is read as an array subscript and pip gets an empty path.
- With `uv`, `scripts/install-hermes-venv.sh "$DIR" "$DIR/.venv" --extra mcp`
  does the same as the `venv` and `pip` lines, from the checkout's `uv.lock`.
- To verify a newer Hermes, refresh the bundled gateway contract and its
  provenance file. The cache path follows the resolved revision. Keep
  latest-upstream experiments separate from the pinned advisory result.
- Its REST contract is the OpenAPI spec in
  [cedricziel/dart-hermes-api](https://github.com/cedricziel/dart-hermes-api),
  which generates the `hermes_api` package this app depends on.

## Voice calls

The hands-free call (`docs/voice-calls.md`, `openspec/changes/voice-conversation`). Device-free first: `flutter test test/voice test/workflows/voice_call_phases_workflow_test.dart test/workflows/hands_free_strip_workflow_test.dart`, then read `build/workflow_screenshots/voice-call-*` and `hands-free-strip-*`. The Dart state machine, the readiness checks, the strip and the teardown order run against fakes and `FakeHermesServer`; no microphone is involved.

Against the throwaway backend (`scripts/dev-backend.sh`, never `~/.hermes`):

1. Contract: `HERMES_DEV_URL=$(scripts/dev-backend.sh url) flutter test test/real_backend_contract_test.dart --plain-name voice` reads `voice-config`, the `voice_chat` slot of `/api/model/auxiliary`, `voice-live/status` and `GET /api/config?include_defaults=false` (an unset `voice.stop_phrases` must be absent). The `speak-stream` check makes a real speech request, so it needs `HERMES_DEV_MODEL_CALLS=1`.
2. A call needs the call button, which is iOS only until the portable bridge ships: use the iOS simulator. The simulator has no microphone worth trusting and CallKit audio is not exercised there; what it shows is the start screen (checks, the Voice model row, the GPT-Live note), the consent switch and Start, the strip and the notices.
3. The dev backend has no speech provider. Edge TTS (the Hermes default) needs `ffmpeg` on the host that runs the dashboard (`which ffmpeg`), network access to Microsoft's service, and a `tts` provider set on the profile; local Whisper needs the `faster-whisper` extra installed and downloads its model on first use. Without them the start screen shows "Configure a speech provider on Hermes" (that is the check working) and the setup request goes to the agent in the chat. Set up a provider in the throwaway home through the agent or the dashboard, never by editing `~/.hermes`.
4. Microphone permission: the simulator asks the first time; `xcrun simctl privacy booted reset microphone <the app's bundle ID>` asks again, and a denied permission shows the settings row on the start screen.
5. Check by eye: consent off means no Start; Start opens the strip on every screen (open settings, switch chat) with End; End closes the microphone first (the strip goes before the notice); a chat opened over the call keeps the strip.

**`voice-device-check`** (a note for whoever has a phone, nothing here replaces it): echo and barge-in. On an iPhone speaker, start a call and let Hermes speak a long reply without talking; the call must not hear itself (no new turn from the reply's own words, the reply must keep speaking). Then talk over it: playback must stop at once and your words go as the next turn only after you pause. Repeat on Bluetooth and a wired headset, and with a phone call coming in. Record each result in the PR, as the roadmap row lists them as not verified until done.

## Call speech fallback

Hermes' speak-stream `fallback` frame is distinct from an `error`. Current
servers also have a sentence-to-PCM adapter for providers without a streaming
API, so lack of a provider streaming API alone does not prove fallback will
occur. Check the installed server's protocol before recommending a provider
change. Never inspect the user's real Hermes config or tokens to do this.

Run `flutter test test/voice/calls test/voice/native_voice_player_test.dart
--dart-define=HERMES_NATIVE_AUDIO_TEST=true` on a host with libmpv available
(see `test/fixtures/voice/README.md`). The call decoder uses libmpv's `ao=pcm`
file output, with mono s16 at 24 kHz, and verifies the selected options because
media_kit's `setProperty` does not propagate libmpv error codes. It must never
use the ordinary voice player's audio-session configuration during CallKit.
Test both Opus and Vorbis Ogg, fallback before/after the final text, speaker
drain, cancellation and late results. These tests establish conversion and
ownership logic; physical iPhone validation still needs to cover echo
cancellation, route changes, lock/background and native audio interruptions.

## Dictation

The composer shows a microphone when the dev backend's profile has usable
speech-to-text (`GET /api/audio/voice-config` with the page's session token as
`X-Hermes-Session-Token`; `stt.reason` must not be `stt disabled` or
`no credentials`). Hermes' default `local` provider reports usable even when
`faster-whisper` is missing; the upload then answers an empty transcript and
the app says "No speech detected".

- `transcribe-stream` and `stt-lease` came in Hermes v0.21.6. The version CI
  pins may be older: the socket is refused (the app uploads) and the lease
  answers 405 (ignored). To try the real socket, build v0.21.6 or newer with
  the recipe above, which needs `python3.14` (its dependencies are pinned for
  3.14), and add `faster-whisper` to that venv. faster-whisper 1.2.1 fails
  with "open() got an unexpected keyword argument 'metadata_errors'" on
  PyAV 16 or newer; `pip install "av<16"` fixes it.
- Local Whisper does not stream (`stt.streaming: false`), so dictation
  uploads the whole clip after stop; live partials need a provider that
  streams.
- Without a microphone in the loop, drive `DictationController` from a
  throwaway test: read PCM from a WAV made with
  `say -o speech.wav --data-format=LEI16@16000 "…"`, feed it through
  `FakeVoiceRecorder.speak`, and point the repository at the dev backend.
  Delete the test before committing.
- The first tap on the microphone in the dev build asks macOS for microphone
  access; allow it by hand. A screenshot can show the waveform but not what
  was heard: speak, tap stop and read the draft.

### On this device

- Account menu (Settings… on macOS) > Dictation > On this device. The dev app
  has to request the language's model once even when the system already has it
  (the request then finishes in well under a second); `swift`/command-line
  probes see the system's models, the sandboxed app only its own.
- The backend logs no requests, so to prove no `/api/audio/` call goes out,
  put a logging TCP forwarder in front of it (a dozen lines of `asyncio` that
  forward bytes and write each `GET /path HTTP` line to a file; `socat` is not
  installed) and launch `flutter run -d macos
--dart-define=HERMES_SERVER_URL=http://127.0.0.1:<proxy port>` yourself:
  `dev-app.sh start` refuses a port the backend's pid doesn't listen on.
  Saving the engine and restarting caught a `voice-config` read made before
  the setting had loaded.
- The iOS simulator has no on-device recognizer (`SpeechTranscriber.isAvailable`
  is false), so it shows "Not available for your language". Use a device.
- Without a microphone in the loop, a throwaway `lib/*_tmp.dart` entry run with
  `flutter run -d macos -t` can feed `say` PCM through `OnDeviceSpeech` in
  3200-byte chunks. Print with `print`, not `stdout`, so it also shows on iOS,
  and delete the file before committing.

## Verify Apple Handoff

Use an isolated backend and invented saved chats. Never install a test build
under an identifier that would replace an existing user app. Inspect the built
bundle IDs first. The macOS Debug app uses `com.cedricziel.hermesApp.dev`, but
the iOS Debug target currently uses the release ID. A physical iOS test needs
an isolated installation and valid signing before it can run safely.

Both test apps must use the same developer Team ID and activity type. Debug
builds advertise `com.cedricziel.hermesApp.continueChat.dev`; release builds
advertise `com.cedricziel.hermesApp.continueChat`. Verify the resolved
`NSUserActivityTypes` in each built Info.plist. Simulator builds and Dart
channel tests do not prove cross-device delivery.

On physical devices signed into the same Apple Account with Wi-Fi, Bluetooth,
and Handoff enabled, open an invented saved chat and choose Hermes from the
other device's Handoff suggestion. Repeat in both directions with the receiver
running and terminated. Check sign-in and app lock, identical thread IDs on
different profiles, a missing chat, an unreachable dashboard followed by retry,
and a reply already running. Confirm that continuing sends no new prompt and
does not stop the source reply. Check a different dashboard with both Cancel
and Connect. Keep addresses and credentials confined to test instances.

The source should withdraw its activity when leaving the chat or locking.
Backgrounding with app lock off should still allow continuation. Open another
chat while a target loads and confirm the late result cannot change selection.
Record any unavailable device or signing checks as outstanding. Do not mark
the physical-device task complete from simulator or method-channel evidence.

## Verify the Ask Hermes service (macOS)

The Services menu entry "Ask Hermes" (`NSServices`, `AskHermesService.swift`)
sends selected text to a new chat's composer. Use an isolated backend and
invented text only.

Refresh the system's list after a build, or the entry may be missing until
logout: `/System/Library/CoreServices/pbs -update`. A dev build and an
installed release build both list "Ask Hermes"; quit the release app or turn
one entry off in System Settings > Keyboard > Keyboard Shortcuts > Services.

Invoke the service without clicking through another app: put text on a unique
pasteboard and call `NSPerformService` from a short script kept outside the
repository, for example `swift /tmp/ask-svc/perform.swift "invented text"`:

```swift
import Cocoa
let pb = NSPasteboard.withUniqueName()
pb.clearContents()
pb.setString(CommandLine.arguments[1], forType: .string)
NSUpdateDynamicServices()
print(NSPerformService("Ask Hermes", pb))
```

Check each spec scenario in `openspec/specs/mac-services`: with the app not
running (cold start, then sign in and see the quote), signed out, app lock on
and locked (only the lock screen until unlock), the main window closed with a
conversation window open, a conversation window key (it keeps its chat and
draft), the window minimized, and whitespace-only text (nothing changes).
Confirm that nothing was sent (no new session on the dashboard) and that no
file in the App Group container (`share/pending.json`) holds the text.

## Verify the Dock menu (macOS)

The Dock icon menu (`DockMenu.swift`, `lib/src/macos/dock/`) holds New Chat,
up to five recent chats of the shown profile and Show Main Window. Use an
isolated backend with invented chats; the builder itself has XCTests in
`macos/RunnerTests` (`xcodebuild test -workspace macos/Runner.xcworkspace
-scheme Runner -destination 'platform=macOS' -only-testing:RunnerTests`).

Right-click (or press and hold) the running app's Dock icon after each step:

- Signed out or not connected: only Show Main Window.
- Signed in: New Chat, the newest chats first (a finished reply moves its chat
  to the top; switching the sidebar profile changes the list), Show Main
  Window. Titles stop at 40 characters.
- App lock on and locked: New Chat and Show Main Window, no titles. Pick New
  Chat and dismiss the prompt: nothing opens, and unlocking later with the
  Unlock button does not open a chat. Pick it again and unlock: an empty new
  chat opens.
- Main window hidden (Cmd-W): a chat pick brings it back with that chat; New
  Chat brings it back with an empty one. A chat open in a conversation window
  comes to the front there and the main window stays hidden.
- Sign out: the menu drops to Show Main Window at once.

## Verify drag out (macOS)

Seed the isolated backend with a chat whose reply names a downloadable file (a
`MEDIA:` or absolute path under the throwaway home) and a Kanban task with an
attachment. A synthetic drag needs mouse-event access that the session often
lacks (`CGPreflightPostEventAccess()` false), so say so and do the drag by
hand when it does.

- Drag the attachment card of a chat onto a Finder window or the Desktop: a
  file with the card's name and the server's bytes appears (compare `cmp` with
  the file on the server side). Repeat with an image thumbnail.
- Drag a task panel row of the Kanban inspector onto the Desktop: the file has
  the attachment's name and bytes. Save and Remove on the row still work, and a
  card dragged between columns still moves and starts no Finder drag.
- Drag a file from Finder onto the chat: it still attaches (the drop side is
  `desktop_drop`).
- A click on a card still selects it and a double-click opens it (see Verify
  Quick Look), text beside a card can still be selected, and the window still
  drags by its toolbar.
- After a drag-out (delivered or cancelled) the next click on a card selects it
  and a double-click opens it, hover works again and no selection keeps growing: the session swallows the
  real button up, so the controller posts a synthetic one.
- Release a drag over the app's own window: nothing is attached to the
  composer and the drag snaps back.
- Delete the file on the server and drag again: no file appears and a
  `drag_out.completed` event with `outcome: failed` is logged (with telemetry
  on).
- Clean up what you dropped on the Desktop.

### Text and chats

- Hover a finished reply and a sent message: a grip appears at the top end;
  none on a reply that is still streaming. Drag the grip into a text app
  (TextEdit, Notes): the Markdown source is inserted; drop it on a Finder
  window: no file. Selecting text in the message still works.
- Drag a chat row of the sidebar onto the Desktop: `<title>.md` holds
  `# <title>` and the same Markdown as Copy transcript. Use a chat longer than
  100 messages that was never opened, so the unloaded pages are read, and
  compare with Copy transcript. A chat with a title like `../x: y` lands as a
  safe name. Select, double-click, right-click and the hover buttons of the row
  still work.
- Stop the backend and drag a chat: no file appears, and with telemetry on a
  `drag_out.completed` event says `kind: thread`, `failure: history`.

## Verify Quick Look (macOS)

Seed the isolated backend with a chat whose reply names an image, a PDF and a
text file (a `MEDIA:` or absolute path under the throwaway home) and a Kanban
task with an attachment. The panel is the system's `QLPreviewPanel`, so check
it on the real window; a widget test only reaches the fake.

- Click a file card: it gets an outline and a fill and nothing opens. Click the
  composer: the selection ends and a typed space is a space. Click the empty
  chat background: the selection ends.
- Double-click the card: "Downloading…", then the file opens in its app. Click
  an image thumbnail once: selected; double-click: the full-screen viewer.
- Select a card, press Space: the panel opens on the file (image, PDF and text
  all render). Space again with the main window key, Space or Escape with the
  panel key, and its close button each close it, and the window that asked is
  key again. Hold Space: one toggle.
- With the panel open, select another card and press Space: the panel swaps to
  that file.
- Watch Console (`log stream --predicate 'process == "Pocketwing"'`) while doing
  this: no "has no controller" or "will raise" line from QLPreviewPanel. Check
  it from the main window, a conversation window and the quick panel.
- Double-click at the pace you really do, slowly too (Settings > Accessibility >
  Pointer Control > Double-click speed): it opens at any speed the system calls a
  double-click.
- Secondary-click a card: it is selected and the menu offers Quick Look, Open,
  Save… in that order. Quick Look shows the panel; it does not toggle it shut.
- Do the same on a Kanban task attachment row in the inspector: double-click
  opens, Space and the menu preview, Save still opens the dialog. Open the same
  file twice: the second time makes no request (`GET
/api/plugins/kanban/attachments/{id}` once in the dev backend's log).
- Delete the file on the server and press Space: no panel, "This file is no
  longer available." on the card, and Space tries again.
- Open the chat in a conversation window (Open in New Window) and repeat Space
  there: the panel opens over that window.
- Sign out with the panel open: it closes and `hermes_media` in the app's
  container cache is gone.
- Drag a card out to the Desktop: nothing opens and the card ends up selected;
  the next double-click still opens it.
- Relaunch after leaving a file in the cache for more than a day (set its mtime
  back with `touch -t`): it is gone after launch.

## Verify Server files (the Files page)

Seed a throwaway folder under the isolated `HERMES_HOME`'s parent, never a real
one, and start a chat in it (the chat's `cwd`):

```bash
mkdir -p "$DEMO/field-notes/reports" "$DEMO/field-notes/empty"
printf 'API_KEY=not-real\n' > "$DEMO/field-notes/.env"
printf '# Notes\n\nSome **text**.\n' > "$DEMO/field-notes/README.md"
ln -s "$DEMO/field-notes/reports" "$DEMO/field-notes/linked-reports"
dd if=/dev/zero of="$DEMO/field-notes/big.bin" bs=1m count=60   # 60 MB
cp some-image.png "$DEMO/field-notes/chart.png"                 # any image
```

Open Files from the Activity panel's "This session" row, the chat header menu
and, on a Mac, View > Show Files (⇧⌘F). Check:

- The list shows folders first; `.env` is hidden until "Show hidden files" in
  the … menu, then shows a lock and "May contain secrets". Opening it asks
  "Continue anyway?" with Cancel the default; Cancel requests nothing (look at
  the dev backend's log: no `read-text`). Continue shows it and closing the
  preview deletes its copy under `hermes_media`.
- The symlink lists as a file at first and opens as a folder after one 400.
- `big.bin` asks "This file is 60 MB. Download it anyway?" on Save; Cancel
  leaves no `.part` file in the cache. Save of a larger file copies by path
  (no memory growth in Activity Monitor).
- The image previews; README.md renders and has a Rendered / Source switch;
  its link asks before opening.
- A Mac: click a row (focus), Space (Quick Look), drag a row to Finder (the
  file is downloaded first), ⌘↑ goes up, ⌘R refreshes, Show Files with another
  chat in front opens that chat's folder; close the page by switching chats.
- App Lock on: lock the app with the preview open; the page and the Quick Look
  panel close and the cache holds no Files download after unlock.
- Point the app at a server without `/api/fs` (stub answering 404): no Files
  row, no menu item, View > Show Files disabled, no error.

## Verify a `hermes://` link

Open the link the way another app would, with the app running and with it
quit (a cold start), against an isolated backend:

- macOS: `open 'hermes://chat?profile=default&id=<threadId>'`. A dev build is
  registered by launching it once; `lsregister -dump | grep -i hermes://` shows
  which build owns the scheme when several are installed.
- iOS simulator: `xcrun simctl openurl booted 'hermes://new?prompt=Hello%20there'`.

Check each kind from `openspec/specs/deep-links`: `chat` (also an id older
than the first page, and one that is gone: "Could not open that chat."),
`new` with `prompt` (composer filled, nothing sent) and with `dictate=1`,
`requests` (the chat of the oldest open request, else the chat list),
`kanban` and `schedules` (with `job=<id>`), and a malformed link such as
`hermes://memory` (nothing happens). A link opened on the sign-in screen is
applied after sign-in. With App Lock on, the chat is open behind the lock
screen. With telemetry on, the breadcrumbs `deeplink.opened` and
`deeplink.ignored` appear in a crash record and hold no URL, id or prompt.

## Verify the iPad keyboard commands

`ios/Runner/KeyCommandMenu.swift` puts the Mac commands into the iPadOS menu
bar and the ⌘-hold list (`lib/src/macos/ipad_menu_bridge.dart`, channel
`hermes_app/menu`). This Xcode may have no Simulator.app, and `simctl` cannot
press keys, so drive the keyboard with an XCUITest instead:
`app.typeKey("n", modifierFlags: .command)` in a throwaway UI-test bundle
(outside the repo, built with `xcodebuild test -destination id=<ipad udid>` and
`XCUIApplication(bundleIdentifier: "com.cedricziel.hermesApp")`). The first key
after a launch is swallowed, so press a harmless chord first.

- Install a debug build (`flutter build ios --simulator -d <udid> --debug`),
  then `xcrun simctl spawn <udid> log stream --predicate 'eventMessage CONTAINS "..."'`
  to read temporary `NSLog` lines (remove them afterwards). Flutter sees a key
  first and UIKit runs the command of an enabled item once; a disabled item's
  chord only reaches Flutter.
- To look at the menu tree, log `builder.menu(for: .root)` recursively from
  `buildMenu(with:)`; the rendered menu bar is not in the accessibility tree.
- ⌘N starts a chat, ⌘F focuses the sidebar search (only while the sidebar is
  beside the chat), ⇧⌘P is disabled with no chat, ⌘A/⌘C/⌘V still edit the
  composer. Kanban retitles ⌘N to New Task. The chat screen needs a repository
  for Find, so a mock-data ChatScreen shows ⌘F disabled.

## Verify the app icon quick actions (iOS, Android)

The items are set by the app (not Info.plist), so sign in once first. On a
simulator, long-press the icon: Simulator has no 3D Touch, so use a device,
or press and hold the icon on the Home Screen (iOS 13+ shows the menu).
Android: `adb shell cmd shortcut get-shortcuts com.cedricziel.hermes_app`
lists the dynamic shortcuts (the Android SDK and an emulator are needed).

Check: New Chat, Dictate and the two newest named chats appear, in that
order (iOS shows four items at most). Pick each with the app running and
after quitting it (cold start; the iOS plugin must deliver the launch item
under `FlutterSceneDelegate`, so confirm that once on a device). A reply
finished in a new chat moves it to the top. With App Lock on only New Chat and
Dictate remain; signed out, none do. With telemetry on, `quick_action.used`
holds `kind` only and the breadcrumb `quick_action.opened` holds `kind` and
`cold_start`.

## Verify the App Intents and controls (iOS)

The intents (New Chat, Dictate, Open Chat), the Chat and Profile pickers and
the three controls read only the surface snapshot, so sign in and load chats
first. Siri is not available in the simulator and `xcrun simctl` can neither
run an intent nor tap, so use a simulator window (Simulator.app) or a device.

- Shortcuts app: the "Pocketwing" tile lists New Chat, Dictate and Open Chat (the
  App Shortcuts); tap one to run it. In the editor, add "Open Chat" and open
  its Chat parameter: the recent chats are listed newest first, with the
  profile as subtitle when chats of several profiles are offered; an unnamed
  chat reads "New chat" with profile and age. With App Lock on no chats are
  listed.
- Controls: Control Center, "+" , "Add a control", search "Pocketwing": New Chat,
  Dictate and Open Chat (choose a chat when adding it; the label stays "Open
  Chat", never the title). On the Lock Screen they ask to unlock first. The Action button and
  the Lock Screen's control slots take the same controls.
- Each run must land in the app on the `hermes://` link the intent builds
  (`new`, `new?dictate=1`, `chat?profile=&id=`). Run it with the app killed to
  check the cold start. If a link does nothing, `xcrun simctl openurl booted
'hermes://new?dictate=1'` tells the intent (`OpenURLIntent`) apart from the
  link handling.
- After a chat is renamed, the new title should be spoken-matchable within a
  moment: the app calls `refreshShortcuts` on `hermes_app/intents` after each
  changed snapshot write.
- `swift test` in `ios/HermesSurfaceKit` runs the entity queries and the
  links without a simulator.

### Ask Hermes (iOS)

"Ask Hermes" is in the Shortcuts app's "Pocketwing" tile; Siri is not available in
the simulator, so run it from Shortcuts. Start the backend with
`HERMES_DEV_MODEL_CALLS=1` (`scripts/dev-backend.sh`) and sign in once.

- App killed: the ask starts a background engine (`intentsMain`). Run it and
  expect the reply text as the shortcut's output and in its dialog, and a new
  chat in the app afterwards.
- App running (in front or in the background): the same, in the app's own
  engine; no second engine starts.
- A slow question ("write a 1000 word essay"): at 25 s the dialog says "Still
  working — I'll notify you." and a "Reply ready" notification arrives when it
  finishes, if the app is still alive. An answer given in place posts none.
- An approval: ask something that needs a command and expect "Hermes needs your
  answer. Open the chat in Pocketwing." plus the approval notification, never the
  command in the dialog.
- Signed out, no network or server down: "Sign in to Hermes first.", "Can't
  reach your Hermes server." Nothing is sent in either.
- App Lock on: iOS asks to continue in the app, which opens on a new chat with
  the question in the composer, unsent, behind the lock screen.
- Chat parameter: pick a chat; the prompt must land in that chat, in its own
  profile. Ask the same chat again while its first answer still streams: the
  second ask says "Added to the running chat."
- A slow question whose app is then suspended: the chat is announced by the next
  background run ("Reply ready") through `RunningReplies`; stop the server
  right after "Still working" to see "Couldn't send your question", whose tap
  opens a new chat with the question in the composer, unsent.
- `swift test` in `ios/HermesSurfaceKit` covers the clock, the words and the
  Markdown stripping; `flutter test test/intents` the Dart side.

### Pending Requests and Answer Approval

Raise an approval on the dev backend first (`scripts/dev-backend.sh start`,
then in the app send a prompt that makes the agent run a command with approvals
set to `manual`, as `test/real_backend_contract_test.dart`'s scripted-model
profile does) and leave it unanswered. Then, in the Shortcuts app with the app
killed and again running:

- "Pending Requests" (also "What does Pocketwing need" to Siri on a device): says
  the count and the chat's title with "is waiting for your approval", never the
  command. Turn the server off: it says "As of <time>," with the last list.
  With App Lock on: "N requests are waiting. Open Pocketwing to see them.".
- "Answer Approval": the Request parameter lists the approval by chat title,
  "Approval" and its age. It asks to unlock, then asks which Choice when none is
  set, then shows the command and asks to confirm. Check Once (the chat goes
  on), Deny (no confirmation), a Choice the approval does not offer, and
  answering in the app first ("That request is no longer waiting."). The
  request should leave the list and the app icon badge afterwards.
- With App Lock on: "Open Pocketwing to answer this request.", nothing is sent.
- The Dart side logs `intent.answer_approval` (`outcome`, `choice`) when
  telemetry is on; the command must not appear in any attribute.

## Watch companion verification

For watch changes, follow [the isolated watch procedure](../../../.agents/skills/verify-watch/SKILL.md).
Core tests do not establish native delivery or device lifecycle behavior.

## Watch send recovery

Follow `.agents/skills/verify-watch/SKILL.md` for isolation and the user's simulator
constraints. Run one headless Flutter check at a time with `--concurrency=2`.
Use cloud CI for native compilation and tests. Do not run local native builds
or simulators without renewed user authorization. Record native layout,
accessibility, notifications, and real sleep/wake cases as unavailable unless
verified on an isolated physical device pair.

Exercise these recovery cases using invented requests:

- Restart the watch before acknowledgement. Restore the same send ID and original
  `createdAt`, then Check result only after a fresh v2 handshake with `sendState`.
- Sleep/wake with pending and uncertain delivery. Keep the outgoing message;
  working placeholders must never become completed assistant answers.
- Attempt Check result before Send again. Confirm the duplicate-risk warning and
  verify one fresh ID; cancel it and verify no submission. An edited replacement
  requires the same confirmation and must not edit the uncertain original.
- Return pending, uncertain with or without a bound thread, and terminal not_sent.
  Open chat remains ordinary history and cannot prove the original completion.
- Use an older phone without sendState and an unsupported protocol. Expect update
  guidance without unsafe Try again or automatic replay.
- Expire original first-dispatch validity or move device time ahead. Check the
  watch and phone clocks; never refresh the original timestamp automatically.
  A deliberate new request gets its own timestamp after recovery guidance.
- Change context or revision during a status lookup. Purge private records and
  reject late responses before visible state or disk writes can change.
- Make protected-file deletion fail during logout, restart, and attempt a late
  write. The persisted invalidation tombstone must prevent restoration and writes.
- Fill recovery capacity. Refuse new sends without evicting unresolved records.
  Forget recovery releases local and detached phone records, never server work.

The native demo modes are `recovery_pending`, `recovery_uncertain`,
`recovery_no_thread`, `recovery_not_sent`, `recovery_unsupported`,
`recovery_capacity`, and `recovery_confirmation`. They complement SwiftUI previews;
preview rendering and headless tests do not prove paired-device delivery.

## Agent warning cards

Run `flutter test --concurrency=1 test/gateway/warning_mapper_test.dart test/gateway/warning_transport_test.dart test/chat_warning_state_test.dart test/chat_warnings_test.dart test/agent_notice_card_test.dart test/tool_call_group_test.dart test/gateway/gateway_contract_test.dart` before native inspection. These tests cover owning-session delivery, reconnect replay, notices between turns, keyed replacement and withdrawal, TTL timers, collapsed tool-risk markers, and failure cleanup.

In the isolated client, inspect a sticky notice and its expanded text, dismiss it, and verify that a keyed replacement does not retain an earlier expiry timer. A tool-risk finding must match both runtime session and tool ID, and redacted output must remain redacted. Observe ordinary reply settlement independently of notice display. Synthetic event injection is verification-only; never patch or drive a personal backend to produce these states.

## Session status and recovery cards

Run `flutter test --concurrency=1 test/chat_session_state_test.dart test/gateway/session_state_mapper_test.dart test/gateway/session_state_transport_test.dart test/session_status_card_test.dart test/gateway/gateway_contract_test.dart` before native inspection. Control snapshots, transient waits, and hydration progress must leave ordinary reply settlement unchanged. A delayed read cannot overwrite a newer control event, and an optional read timeout cannot postpone the turn silence probe.

In the isolated client, inspect compact and expanded goal, loop, and heartbeat details with reported counts. Clear a transient wait and check that persistent control remains visible. Show a hydration failure, reopen the session, and check that loaded history remains. Reclaim the owning runtime, check that pending requests expire and actions stop, then reopen and check that queued prompts stay paused until explicit review. Observe a session on an older gateway that refuses `session.control.read`; ordinary chat must remain usable. Synthetic event injection is verification-only and requires a disposable backend.

## Agents of a chat: stop and redirect

The Activity panel lists a chat's delegated agents (Now, This session), opens one agent's detail and can stop it or send it a note (`openspec/changes/subagent-control`, `docs/architecture/chat.md` "Agents of a chat"). Device-free checks first:

```bash
flutter test test/chat/subagents test/chat/activity test/workflows/subagent_control_workflow_test.dart test/gateway/agent_work_transport_test.dart
```

The workflow test drives the real `ChatScreen` on an iPhone and a Mac (light and dark) and on an Android phone (light), and writes `build/workflow_screenshots/subagent-control-*`. Look at them: the detail's state line (Running · time · tools), Recent output with its hanging indent, the note field with a visible "Send to agent" label, the tinted Stop agent button, the confirmation (Cancel first, red Stop agent, two text buttons on Android) and, after the stop, "This agent was stopped." with no "Stopping…" under it.

Against a real backend, only the throwaway dashboard from `scripts/dev-backend.sh` (never the real `~/.hermes`):

1. Hermes needs a model that makes the parent call `delegate_task` with two goals, and whose child turns (told apart by their system prompt) run a `terminal` `sleep 30` before answering. `scripts/fake_tool_model.py` has no such turn yet and the contract test's `_serveScriptedModel` only runs one terminal call; add the delegating turn there first. This section was written from the Hermes source in design.md and has not been run against a backend. Use `HERMES_DEV_MODEL_CALLS=1` with a paid model only if the user allows it.
2. Send a prompt that delegates. Two rows appear under Now with a running dot. Open one (row, or the transcript card's chevron): the detail shows Recent output and refreshes every 2 s.
3. Stop agent asks first; Cancel sends nothing. Confirm: exactly one `subagent.interrupt`, "Stopping…", then "Stopped" while the parent goes on. Check the lineage case too: a running agent that `subagent.list` still shows after the session's runtime was rebuilt answers `found: false`, and the detail must say "Hermes doesn't let this device stop or redirect this agent. It keeps running." and not "This agent had already finished."
4. Type a note to the other agent and press Send to agent: one `subagent.steer`, the composer's draft is untouched, and nothing is added to the chat. A note that lands after the agent's last tool batch is reported as "Your note didn't reach the agent. It had finished first."; typed text still unsent when a stop is accepted or the agent ends reads "Not sent" with Copy.
5. A conversation window (a second window on the same chat) lists the agents but offers no Stop or note, and reads nothing.
6. An older Hermes without `subagent.*`: rows still come from frames and nothing shows an error. The app never probes, so Stop and the note field are offered; pressing one shows "This server can't stop agents." (or the note equivalent) and removes that control.

Goals, tool names, output and notes must never appear in breadcrumbs, spans or logs; the privacy test in `test/chat/subagents/bound_activity_panel_agents_test.dart` checks this for breadcrumbs and app events, and `subagent_repository_test.dart` checks the `subagent.rpc` span; `Exported telemetry` above shows how to read what was exported.

## Server care: restart, update, check

The Server screen (`docs/architecture/app-shell.md`, "Server care") needs a
throwaway backend from `scripts/dev-backend.sh`, never the real `~/.hermes`.
Device-free first: `flutter test test/server_care test/workflows/server_care_workflow_test.dart`
and look at `build/workflow_screenshots/server-care-*`.

1. Restart: open Server, press Restart gateway. The question comes first
   (Cancel sends nothing); confirm and watch the headline and the row go
   Restarting, Waiting, Running again. Exactly one `POST /api/gateway/restart`
   in the backend log. With the gateway off, Start gateway asks nothing.
2. Update: the backend must be a git checkout behind its remote (clone
   hermes-agent, reset it a few commits back, point `dev-backend.sh` at it).
   Updates shows "Update available"; Update Hermes asks first. Watch the four
   steps, the dashboard restart (the banner above every destination), and the
   receipt outcome. Leave the page and relaunch the app mid-update: it
   resumes within an hour. Note whether the bearer session survives the
   restart (design.md, task 7.3).
3. Check: Run a check opens the page and runs `hermes doctor` (read-only). Break
   something in the throwaway `HERMES_HOME` (a bad token in `config.yaml`) to see
   problems, fixes and the copy button. The result stays when you leave the
   page and goes on lock, sign-out, server change and profile switch.
4. Logs and check output can hold paths: on Android the window is secure and
   on iOS the app switcher shows a blank page while either page is up.

## Background request alert retry

Run `flutter test --concurrency=1 test/local_notification_service_test.dart test/background/background_refresh_test.dart`. A posting result records OS acceptance of the attempt, not observed delivery. In the isolated client, leave a synthetic approval pending, simulate one native posting failure, then allow a later live check to post it. Verify that failed or denied attempts remain eligible and that accepted attempts save only the represented request marks. Interrupt after acceptance but before mark persistence; a later check must replace the same notification ID. Resolve the approval before a retry and verify that no stale request is announced. Keep App Lock text generic and use only disposable client state.

## Chat working directory

The row above a new chat's composer, the header line, the picker and Change Folder (`openspec/changes/chat-working-directory`, `docs/architecture/chat.md` "Working directory"). Device-free first: `flutter test test/workspaces test/workflows/working_directory_workflow_test.dart`, then read `build/workflow_screenshots/working-directory-*` (phone/Android, iPad, desktop, Mac, light and dark, a German pass, loading, offline, error, an older server).

Against the throwaway backend from `scripts/dev-backend.sh` (its own `HERMES_HOME`, never `~/.hermes`):

1. Make folders and repos on the machine the dashboard runs on: `mkdir -p /tmp/wd/{alpha,beta} /tmp/wd/repo-one /tmp/wd/repo-two && git -C /tmp/wd/repo-one init && git -C /tmp/wd/repo-two init`. A repo shows under Recent only after a chat ran in it (or a scan found it); a project is a row of `$HERMES_HOME/projects.db`: create it with the dashboard's Projects page, or `HERMES_HOME=<dev home> hermes projects create` (unverified: this command was not checked against a Hermes; look at `hermes --help` first), with `/tmp/wd/alpha` and `/tmp/wd/beta` as its two folders. Set `desktop.repo_scan_roots: [/tmp/wd]` in the dev profile's `config.yaml` to get "Look for projects on your server" working; leave it empty to see "No folders to scan. Scan folders are set on the server."
2. New chat: the row says "Runs in <default folder>" with "Server default". Pick the project folder, send a message, then `GET /api/sessions` must show that `cwd`, and the header line must name it. Remove the folder between pick and send to see the "Hermes started in … instead of …" notice.
3. Browse and Type a path: a folder with no read permission (`chmod 000`) leaves "Use" enabled with "Hermes may not be able to work here."
4. `HERMES_DASHBOARD_FILES_ROOT=/tmp/wd scripts/dev-backend.sh restart` (the variable locks `/api/fs/*` to that root): the first Browse read outside it answers 403 and Browse hides itself; projects and Type a path still work; going up past the root inside Browse says "outside what this server lets you browse".
5. Move: details > Change folder… > pick another folder > the confirmation (Cancel first) > "Folder changed to …" and the chat regroups under the new folder in the list with the selection kept. Send is held while the move is in flight.
6. A profile with its own `terminal.cwd`: a pick still wins (`cwd_explicit`) and the default row shows the profile's folder.

Folder paths, project names and branches must not appear in breadcrumbs, spans, logs or the surface snapshot; `test/workspaces/workspace_telemetry_test.dart` checks them.

## Server care: status, logs, usage and the server check

`openspec/changes/server-care`. Device-free first: `flutter test test/server_care`. Its `recorded*` fixtures are real answers of Hermes `d923a5eb`; re-record them from a throwaway backend (`scripts/dev-backend.sh start`, never the real `~/.hermes`) when the pin moves, and replace paths, the install id and model ids.

Against the throwaway dashboard, with the page token from its `index.html` in `X-Hermes-Session-Token`:

1. Reads the contract test makes (`HERMES_DEV_URL=… flutter test test/real_backend_contract_test.dart --plain-name 'server care'`): `/api/status`, `/api/health`, `/api/hermes/update/check`, `/api/logs?file=agent|errors|gateway`, `/api/analytics/usage?days=7`. A fresh backend has `gateway_state: null`, `overall: "degraded"`, `version: "unknown"` (a git checkout) and an update check with `behind: null`.
2. The server check: `POST /api/ops/doctor?profile=default`, then poll `/api/actions/doctor/status?lines=400` until `running` is false. Takes about 5 s, exits 1 when it found something, and its log is plain text without ANSI escapes. It never passes `--fix`.
3. Usage with a turn: run one scripted-model turn (`_serveScriptedModel` in the contract test) and read `/api/analytics/usage?days=7&profile=<that profile>` before the profile is deleted.

Not run offline, so not reproducible here: `POST /api/hermes/update` (on a git install it updates the checkout the backend runs from, so never call it against the pinned install; an update needs a throwaway git clone that is behind its remote), and gateway restart or start (`hermes gateway restart` may touch a service manager outside the throwaway home). Treat the update and restart steps of `openspec/changes/server-care/tasks.md` 7.1 and 7.3 as open until someone runs them on a disposable machine.
