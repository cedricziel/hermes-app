# Spec Delta

## Purpose

Gives the app the parts of Hermes' desktop surface it can actually serve: window awareness through the `window.read` bridge and an agent-set light/dark mode, with fast refusals for the bridges that belong to panes this client does not have.

## ADDED Requirements

### Requirement: Desktop session surface

On macOS, Windows and Linux the system SHALL create and resume chat sessions, and create a Bot Chat, with the Hermes source `desktop`, so the backend offers the `desktop_ui` toolset. On iOS and Android it SHALL keep the source `hermes_app`. A backend that does not offer the toolset SHALL keep ordinary chat usable, and the system SHALL NOT change the source of a session another client created.

#### Scenario: Desktop platform creates a chat

- **WHEN** a chat is created on macOS, Windows or Linux
- **THEN** `session.create` carries `source: desktop` and the reply works as before

#### Scenario: Desktop platform creates a Bot Chat

- **WHEN** a Bot Chat is created on macOS, Windows or Linux
- **THEN** its `session.create` carries `source: desktop`

#### Scenario: Mobile platform creates a chat

- **WHEN** a chat is created on iOS or Android
- **THEN** `session.create` carries `source: hermes_app`

#### Scenario: Old backend

- **WHEN** the backend does not offer the desktop toolset or never asks a bridge
- **THEN** sending, streaming, approvals and the thread list are unchanged

### Requirement: Window below the app

The system SHALL answer a `window.read` request for the chat it is showing with `value`, a JSON string holding `window`, `frontmost` and `platform`. `window` SHALL be the first window of another process behind the app's main window that overlaps it, and `frontmost` the first window of another process in front-to-back order, or null. `window` SHALL hold `app`, `bounds`, `id`, `pid` and `title`; `frontmost` SHALL hold `app` and `title` only. It SHALL read metadata only, never pixels.

#### Scenario: Another app sits behind Pocketwing

- **WHEN** a browser window overlaps the Pocketwing window and no other process window is in front
- **THEN** the answer names the browser as `window` and as `frontmost`, with its bounds and id

#### Scenario: Only Pocketwing windows are visible

- **WHEN** every on-screen window belongs to the app
- **THEN** the answer holds `window: null` and `frontmost: null`

#### Scenario: No overlap

- **WHEN** the nearest other-process window does not overlap the app window
- **THEN** `window` is null while `frontmost` still names that window

### Requirement: The main window is the reference

The system SHALL identify the app's main window by its OS window id and use its bounds as the reference. A conversation window or another window of the same process SHALL NOT stand in for it. Every bridge SHALL decline while the main window is not visible. When the main window is hidden, minimized, on another Space or missing from the on-screen list, `window.read` SHALL decline with `4404`; `{error, platform}` is reserved for enumeration failure on a visible host.

#### Scenario: A conversation window sits above the main window

- **WHEN** a conversation window of the app is in front and the main window is behind it
- **THEN** the overlap is measured from the main window, not the conversation window

#### Scenario: The main window is hidden

- **WHEN** the main window is minimized or hidden
- **THEN** the answer is the `4404` decline and no other window's geometry is sent

### Requirement: Window enumeration failure

The system SHALL answer `{error, platform}` when it cannot enumerate windows, and SHALL NOT wait for a bridge timeout. macOS SHALL enumerate on-screen windows front to back. Windows and Linux SHALL answer the unavailable object in this change. Titles SHALL be passed through only when the OS already grants access to them; the system SHALL NEVER trigger a permission prompt, and a withheld title SHALL be an empty string with a `note` that says the OS withholds it.

#### Scenario: Screen Recording not granted on macOS

- **WHEN** the app may not read other apps' window titles
- **THEN** the answer holds the app names and bounds, empty titles, and a note, and no permission dialog opens

#### Scenario: Windows or Linux

- **WHEN** the bridge is asked on Windows or Linux
- **THEN** the answer is `{error, platform}` describing that this build cannot enumerate windows

### Requirement: Resuming a foreign session

When this app resumes a chat another client created, it SHALL leave that chat's stored source as it is and send this app's platform source on the resume, so the live runtime uses the surface that is rendering it. The app SHALL NOT rewrite the stored source.

#### Scenario: A phone chat resumed on a Mac

- **WHEN** a chat created on a phone is opened on macOS
- **THEN** the stored source stays the phone's, and the resumed runtime uses `desktop`

### Requirement: Bridge scope and declines

The system SHALL answer a window-owned bridge only for a chat the main window shows, while the app is in front, unlocked and on the visible detail page. It SHALL recheck that state and connection ownership after the native enumeration, before sending metadata. Any other request SHALL be answered at once with `4404` and no result, so another attached desktop can answer; the backend settles when every client declined. A phone, conversation window or quick panel SHALL decline.

#### Scenario: Chat not on screen

- **WHEN** `window.read` arrives for a chat this window does not show
- **THEN** the response is error 4404 and no window data is sent

#### Scenario: App locked or in the background

- **WHEN** the bridge arrives while App Lock covers the app or the app is not in front
- **THEN** the response is error 4404

#### Scenario: User switches chats mid-turn

- **WHEN** the user opens another chat before the bridge is answered
- **THEN** the answer is 4404 and the locked or hidden chat exposes no window data

### Requirement: Bridges without a pane

The system SHALL answer `terminal.read`, `preview.read`, `preview.act` and `tour` for a shown chat at once with `{success: false, error}` naming what this app lacks, SHALL answer `theme.pick` with `{cancelled: true}`, and SHALL leave `setup_beat` refused with JSON-RPC error `-32601`. It SHALL NOT invent terminal text, page text, tour state or onboarding answers, and SHALL create no terminal pane, browser preview, tour overlay or onboarding card.

#### Scenario: Agent reads the terminal

- **WHEN** `terminal.read` arrives for the shown chat
- **THEN** the tool receives a failure saying this app has no in-app terminal, and no text is made up

#### Scenario: Agent drives a preview

- **WHEN** `preview.act` arrives for the shown chat
- **THEN** the tool receives a failure saying this app has no in-app browser preview

#### Scenario: Agent asks for a theme card

- **WHEN** `theme.pick` arrives for the shown chat
- **THEN** the response is `{cancelled: true}` and no picker is drawn

#### Scenario: Agent asks for onboarding

- **WHEN** `setup_beat` arrives for a session this app is replying in
- **THEN** the response is JSON-RPC error `-32601` and no onboarding card is drawn
- **AND** a `setup_beat` for a session this app is not replying in is left for the client that is

### Requirement: Replayed bridge answers

When the backend replays a bridge after a reconnect, the app SHALL release a cached answer only after re-checking that this window still shows the chat and is authorized under the expiry generation the answer was made under. It SHALL NOT enumerate again to do so.

#### Scenario: A replayed window answer

- **WHEN** the backend replays a bridge this window already answered
- **THEN** a current answer is released only if the chat is still shown and authorized; otherwise the replay is declined with `4404`

### Requirement: Desktop bridge privacy

Window metadata, app names and titles SHALL be sent only in the bridge response for the requesting session. The app SHALL NOT write them to preferences, logs, spans, breadcrumbs or crash reports, nor show them in its UI: the `read_window_below` card SHALL show a fixed sentence instead of its input or result, live and from history. The backend may echo and store the result with the conversation, outside the app's state. The app SHALL NOT keep a window history.

#### Scenario: Bridge answered

- **WHEN** a window answer is sent
- **THEN** the span holds `bridge`, `outcome`, `platform` and the server attributes, the exported log event holds `bridge`, `outcome` and the connection's existing `hermes.*` server attributes, and the breadcrumb holds `bridge` and `outcome`; none holds an app name, title, bounds or id

### Requirement: Desktop bridge backend contract

The system SHALL use the pinned Hermes gateway contract and no new route. `window.read` SHALL answer `{value: <JSON string>}` and a decline SHALL use code `4404`, which the pinned backend turns into its "no window is showing this chat" tool failure. A backend that does not list the bridges SHALL never send them, and the app SHALL ignore an unknown bridge without breaking the socket.

#### Scenario: Older backend without bridges

- **WHEN** the contract does not list `window.read`
- **THEN** no bridge is sent, chat keeps working, and nothing is logged as a failure
