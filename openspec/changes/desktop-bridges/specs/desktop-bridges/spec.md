# Spec Delta

## Purpose

Gives the app the parts of Hermes' desktop surface it can actually serve: window awareness through the `window.read` bridge and an agent-set light/dark mode, with fast refusals for the bridges that belong to panes this client does not have.

## ADDED Requirements

### Requirement: Desktop session surface

On macOS, Windows and Linux the system SHALL create and resume chat sessions with the Hermes source `desktop`, so the backend offers the `desktop_ui` toolset. On iOS and Android it SHALL keep the source `hermes_app`. A backend that does not offer the toolset SHALL keep ordinary chat usable, and the system SHALL NOT change the source of a session another client created.

#### Scenario: Desktop platform creates a chat

- **WHEN** a chat is created on macOS, Windows or Linux
- **THEN** `session.create` carries `source: desktop` and the reply works as before

#### Scenario: Mobile platform creates a chat

- **WHEN** a chat is created on iOS or Android
- **THEN** `session.create` carries `source: hermes_app`

#### Scenario: Old backend

- **WHEN** the backend does not offer the desktop toolset or never asks a bridge
- **THEN** sending, streaming, approvals and the thread list are unchanged

### Requirement: Window below the app

The system SHALL answer a `window.read` request for the chat it is showing with `value`, a JSON string holding `window`, `frontmost` and `platform`. `window` SHALL be the first window of another process behind the app that overlaps the app window, and `frontmost` the first window of another process in front-to-back order, or null. Each window SHALL hold `app`, `bounds`, `id`, `pid` and `title`. The system SHALL read metadata only and SHALL never capture pixels.

#### Scenario: Another app sits behind Hermes

- **WHEN** a browser window overlaps the Hermes window and no other process window is in front
- **THEN** the answer names the browser as `window` and as `frontmost`, with its bounds and id

#### Scenario: Only Hermes windows are visible

- **WHEN** every on-screen window belongs to the app
- **THEN** the answer holds `window: null` and `frontmost: null`

#### Scenario: No overlap

- **WHEN** the nearest other-process window does not overlap the app window
- **THEN** `window` is null while `frontmost` still names that window

### Requirement: Window enumeration failure

The system SHALL answer `{error, platform}` when it cannot enumerate windows, and SHALL NOT wait for a bridge timeout. macOS SHALL enumerate on-screen windows front to back. Windows and Linux SHALL answer the unavailable object in this change. Titles SHALL be passed through only when the OS already grants access to them; the system SHALL NEVER trigger a permission prompt, and a withheld title SHALL be an empty string with a `note` that says the OS withholds it.

#### Scenario: Screen Recording not granted on macOS

- **WHEN** the app may not read other apps' window titles
- **THEN** the answer holds the app names and bounds, empty titles, and a note, and no permission dialog opens

#### Scenario: Windows or Linux

- **WHEN** the bridge is asked on Windows or Linux
- **THEN** the answer is `{error, platform}` describing that this build cannot enumerate windows

### Requirement: Bridge scope and declines

The system SHALL answer a window-owned bridge only for a chat the main window is showing, while the app is in front and unlocked. Any other request SHALL be answered at once with JSON-RPC error `4404` and no result, so another attached desktop client can answer; the backend settles when every client declined. A `window.read` answer SHALL be sent only to the requesting session and SHALL NOT be recorded by the app.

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

The system SHALL answer `terminal.read`, `preview.read`, `preview.act`, `tour`, `theme.pick` and `setup_beat` for a shown chat at once with `{success: false, error}` naming what this app lacks, and SHALL NOT invent terminal text, page text, tour state or onboarding answers. It SHALL create no terminal pane, browser preview, tour overlay or onboarding card.

#### Scenario: Agent reads the terminal

- **WHEN** `terminal.read` arrives for the shown chat
- **THEN** the tool receives a failure saying this app has no in-app terminal, and no text is made up

#### Scenario: Agent drives a preview

- **WHEN** `preview.act` arrives for the shown chat
- **THEN** the tool receives a failure saying this app has no in-app browser preview

### Requirement: Desktop bridge privacy

Window metadata, app names and titles SHALL appear only in the bridge response for the requesting session. They SHALL NOT be written to preferences, logs, spans, breadcrumbs or crash reports, and SHALL NOT be shown in the app's own UI. The app SHALL NOT store a window history or read windows at any other time.

#### Scenario: Bridge answered

- **WHEN** a window answer is sent
- **THEN** the trace, log event and breadcrumb hold a fixed outcome and platform only, with no app name, title, bounds or id

### Requirement: Desktop bridge backend contract

The system SHALL use the pinned Hermes gateway contract and no new route. `window.read` SHALL answer `{value: <JSON string>}` and a decline SHALL use code `4404`, which the pinned backend turns into its "no window is showing this chat" tool failure. A backend that does not list the bridges SHALL never send them, and the app SHALL ignore an unknown bridge without breaking the socket.

#### Scenario: Older backend without bridges

- **WHEN** the contract does not list `window.read`
- **THEN** no bridge is sent, chat keeps working, and nothing is logged as a failure
