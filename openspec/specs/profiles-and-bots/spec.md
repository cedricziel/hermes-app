# Profiles and Bots Specification

## Purpose

Hermes can run several profiles, each with its own sessions, and can run as a bot on messaging platforms such as Telegram. This spec covers the two screens the chat sidebar links to: Profiles, where the user picks the profile the chat shows, and Bots, where the user switches messaging platforms on or off, enters their credentials, and pairs a Telegram bot. It describes the behaviour of the code as it is today.

## Requirements

### Requirement: Profile list

The system SHALL list the profiles of the connected dashboard, marking the active one, and SHALL offer a Retry when loading fails.

#### Scenario: Profiles are listed

- **WHEN** the Profiles screen opens
- **THEN** a progress indicator shows while loading, then each profile appears with its display name (or its name when it has none), a subtitle of its description, model and "N skills" joined by " · ", and an "Active" chip on the profile the dashboard reports as active

#### Scenario: Rows that do not fit are skipped

- **WHEN** a profile row has no non-empty string name
- **THEN** that row is left out

#### Scenario: Loading fails

- **WHEN** loading the profiles fails
- **THEN** the screen shows "Could not load profiles" with a Retry button that loads them again

#### Scenario: Entry point

- **WHEN** the chat sidebar has a profiles repository
- **THEN** it shows a Profiles entry that opens this screen, and the entry is not shown otherwise

### Requirement: Switching profile

The system SHALL let the user select a profile for chatting locally without changing the dashboard's active profile, terminal default, or stored profile configuration. The local recipient and the server active profile SHALL be presented as distinct values. This behavior SHALL apply to profile pickers, profile pages, and new-message recipients on every Flutter platform. Only a separately labelled and explicitly invoked terminal-default action SHALL change the server active profile.

#### Scenario: Choosing another profile

- **WHEN** the user chooses a profile different from the server active profile for chatting
- **THEN** the app loads that profile's chats with explicit profile scope and sends no request to change the active profile or profile configuration

#### Scenario: Choosing the active profile when the chat shows another

- **WHEN** the user chooses the server active profile while the chat shows a different profile
- **THEN** the app changes its local chat scope without changing the server active profile

#### Scenario: Choosing the profile already in use

- **WHEN** the user chooses the profile already shown in the chat
- **THEN** selection sends no mutation and does not reload the chat

#### Scenario: Switch is rejected

- **WHEN** loading the selected profile fails or the profile is no longer available
- **THEN** the app shows a recoverable error and sends no message under a fallback profile

#### Scenario: The chat and the CLI default differ

- **WHEN** the profile shown in the chat differs from the server active profile
- **THEN** the app keeps the local selection and distinguishes the chat recipient from the CLI default without synchronizing either value to the other

#### Scenario: Explicit terminal-default action

- **WHEN** the user explicitly invokes a separately labelled terminal-default action
- **THEN** only that action may call POST /api/profiles/active and ordinary messaging does not invoke it implicitly

#### Scenario: Profile-scoped backend contract

- **WHEN** the user lists, creates, resumes, or sends a conversation for a selected profile
- **THEN** the app uses the existing profile-scoped REST session contracts and authenticated /api/ws session.create and session.resume methods with their existing profile arguments and response shapes
- **AND** no new endpoint, response field, or minimum Hermes Agent version beyond the app's existing contracts is required

#### Scenario: Reconnect preserves recipient

- **WHEN** a conversation reconnects after another client changes the server active profile
- **THEN** the conversation resumes with its original explicit profile and leaves the new server default unchanged

### Requirement: Chat scoped to a profile

The system SHALL read and change sessions for the profile the chat shows, since a session id is only unique within one profile.

#### Scenario: Threads of the active profile

- **WHEN** the chat opens
- **THEN** it asks the dashboard for its active profile and lists the sessions of that profile, and reads a session's messages from that same profile

#### Scenario: Active profile unknown

- **WHEN** the active profile cannot be read
- **THEN** the chat asks for sessions without naming a profile, leaving the choice to the dashboard

#### Scenario: Switching discards cached transcripts

- **WHEN** the chat switches profile
- **THEN** it shows the new profile's threads, and a session id that exists in both profiles shows the new profile's transcript

### Requirement: Bot list

The system SHALL list the messaging platforms of the connected dashboard with a switch to turn each on or off.

#### Scenario: Platforms are listed

- **WHEN** the Messaging screen opens
- **THEN** a progress indicator shows while loading, then each platform appears with its name, its description, and a switch reflecting whether it is enabled

#### Scenario: Needs setup

- **WHEN** a platform lacks a credential it requires
- **THEN** its row shows "Needs setup" and its switch cannot be turned on

#### Scenario: Enabled bot that lost its credential

- **WHEN** a platform is enabled but lacks a credential it requires
- **THEN** its row shows "Needs setup" and its switch can still be turned off

#### Scenario: Reported error

- **WHEN** a platform reports an error message
- **THEN** the message is shown in its row

#### Scenario: Switching a bot

- **WHEN** the user switches a platform on or off
- **THEN** the new enabled state is sent and the list is reloaded to show the state the dashboard now reports
- **AND WHEN** the dashboard refuses
- **THEN** the platform stays as it was and the user is told "Could not update this messaging platform"

#### Scenario: Loading fails

- **WHEN** loading the platforms fails
- **THEN** the screen shows "Could not load messaging platforms" with a Retry button that loads them again

#### Scenario: Rows that do not fit are skipped

- **WHEN** a platform row lacks a string `id` or `name`, or the response is not the expected envelope
- **THEN** that row is left out, and an unexpected body yields no platforms

#### Scenario: Entry point

- **WHEN** the chat sidebar has a messaging connection
- **THEN** it shows a Messaging entry that opens this screen, and the entry is not shown otherwise

### Requirement: Bot setup form

The system SHALL let the user open a platform to enter the credentials and settings it reads from its environment, without ever showing a stored value.

#### Scenario: One field per setting

- **WHEN** the user opens a platform
- **THEN** the "Set up <name>" form shows a field per setting, labelled with the setting's prompt (or its key), with its help text (or description) below it, and settings marked advanced are kept in an "Advanced" section that is collapsed unless a required advanced setting is not yet set

#### Scenario: Secrets stay hidden

- **WHEN** a setting is a password
- **THEN** its field hides what is typed
- **AND WHEN** a setting already has a value on the dashboard
- **THEN** the field shows "Set (<redacted value>). Leave blank to keep it." and never the value itself

#### Scenario: Required values

- **WHEN** a required setting has no value on the dashboard and its field is empty
- **THEN** saving is blocked with "Required"
- **AND WHEN** a required setting is already set
- **THEN** it need not be entered again

#### Scenario: Saving sends only what changed

- **WHEN** the user saves
- **THEN** only the non-blank (trimmed) values are sent, together with the keys marked to clear, and the platform's enabled state is left as it was
- **AND WHEN** nothing was entered and nothing is marked to clear
- **THEN** the form closes without a request

#### Scenario: Clearing a value

- **WHEN** a setting is set and not required, and the user taps its clear control
- **THEN** the field is emptied, marked "Will be cleared" and sent in the keys to clear on save
- **AND WHEN** the user taps it again
- **THEN** the setting is kept after all

#### Scenario: Save succeeds

- **WHEN** the dashboard accepts the setup
- **THEN** the form closes and the platform list reloads, where the platform no longer says "Needs setup"

#### Scenario: Save is refused

- **WHEN** the dashboard answers with status 400, 404, 409, 410 or 502 and a `detail` text
- **THEN** the form stays open and shows that text
- **AND WHEN** the failure is of any other kind
- **THEN** the form stays open and shows "Could not save the setup"

#### Scenario: Nothing to set up

- **WHEN** a platform has no settings
- **THEN** the screen says "Nothing to set up for this messaging platform."

### Requirement: Telegram pairing

The system SHALL offer to pair a Telegram bot without the user creating one by hand, on the Telegram platform only: the dashboard's setup service makes a bot, the user claims it by opening a link in Telegram, and then names the Telegram accounts allowed to talk to it. The bot's token SHALL go from the setup service to the dashboard and never to the app.

#### Scenario: Offered for Telegram only

- **WHEN** the setup form of the Telegram platform opens
- **THEN** a "Set up with Telegram" button is shown above the manual fields
- **AND** other platforms do not show it

#### Scenario: Pairing starts

- **WHEN** the pairing screen opens
- **THEN** the dashboard is asked to start a pairing, and the screen shows the link to open, an "Open Telegram" button that opens it in an external app, a "Copy link" button, and "Waiting for you in Telegram"

#### Scenario: Waiting for the claim

- **WHEN** the pairing has started
- **THEN** its status is polled every 3 seconds while the bot is not yet claimed, and polling stops when the screen is left

#### Scenario: Claimed

- **WHEN** the status reports the bot as ready
- **THEN** the screen names the bot (`@username`, when known), and offers a field "Allowed Telegram user IDs" prefilled with the claiming account's numeric user id when Telegram reported one

#### Scenario: Allowed users are validated

- **WHEN** the user finishes with no user id
- **THEN** the screen asks for "at least one Telegram user ID"
- **AND WHEN** an entry is not numeric
- **THEN** it asks for numeric IDs separated by commas, and nothing is sent

#### Scenario: Finishing

- **WHEN** the user finishes with valid comma-separated ids
- **THEN** the ids are sent to apply the pairing, the dashboard saves the token and the ids and switches Telegram on, and the screens close back to the refreshed bot list

#### Scenario: Apply is refused

- **WHEN** applying fails with an explained refusal (status 400, 404, 409, 410 or 502 with a `detail`)
- **THEN** the form stays and shows the reason
- **AND WHEN** it fails otherwise
- **THEN** the form stays and shows "Could not save the setup"

#### Scenario: Pairing cannot start or has expired

- **WHEN** starting the pairing or polling its status fails
- **THEN** the screen shows the dashboard's reason when it gave one, or "Could not reach the Telegram setup", with a "Start again" button that cancels the old pairing and starts a new one

#### Scenario: Incomplete start response

- **WHEN** the start response lacks a pairing id or a link
- **THEN** it is treated as a failure

#### Scenario: Leaving cancels the pairing

- **WHEN** the user leaves the screen before applying
- **THEN** the pairing is cancelled on the dashboard, best effort, and a failure to cancel is ignored

### Requirement: Backend contract

The system SHALL use the following dashboard routes for profiles and bots, and SHALL parse their untyped responses leniently.

#### Scenario: Profile routes

- **WHEN** the app reads or switches profiles
- **THEN** it uses `GET /api/profiles` (envelope `profiles`; per row `name`, `display_name`, `description`, `model`, `provider`, `is_default`, `skill_count`, `gateway_running`), `GET /api/profiles/active` (`active`, `current`) and `POST /api/profiles/active` (body `name`)

#### Scenario: Bot routes

- **WHEN** the app reads or changes messaging platforms
- **THEN** it uses `GET /api/messaging/platforms` (envelope `platforms`; per row `id`, `name`, `description`, `enabled`, `configured`, `state`, `error_message`, `env_vars` with `key`, `prompt`, `description`, `help`, `required`, `is_set`, `redacted_value`, `is_password`, `advanced`) and `PUT /api/messaging/platforms/{id}` (body `enabled`, or `env` and `clear_env`)

#### Scenario: Telegram routes

- **WHEN** the app pairs a Telegram bot
- **THEN** it uses `POST /api/messaging/telegram/onboarding/start` (response `pairing_id`, `deep_link`), `GET /api/messaging/telegram/onboarding/{pairing_id}` (response `status`, where `ready` means claimed, plus `bot_username` and `owner_user_id`), `POST /api/messaging/telegram/onboarding/{pairing_id}/apply` (body `allowed_user_ids`) and `DELETE /api/messaging/telegram/onboarding/{pairing_id}`

### Requirement: Skills entry in the sidebar

The system SHALL show a Skills entry in the chat sidebar beside Profiles and Messaging when the chat has a dashboard connection, opening the Skills page (see the `skills` capability).

#### Scenario: Entry is shown

- **WHEN** the chat sidebar has a connection to the dashboard
- **THEN** it shows a Skills entry that opens the Skills page

#### Scenario: Entry is hidden

- **WHEN** the chat has no dashboard connection
- **THEN** the sidebar does not show a Skills entry

### Requirement: Profile switcher on macOS

On macOS the sidebar SHALL show the profile the chat works in as a card at its top, above the destinations: the profile's initials, name and description. A click SHALL open a menu headed "Profiles" with one item per profile (its name with its home directory below, a check on the current one), then "New Profile…" and "Manage Profiles…". Picking another profile SHALL switch to it as the Profiles screen does: the dashboard is asked to make it active, and the chat lists that profile's threads; a refusal SHALL be reported as "Could not switch profile" and change nothing. Picking the current profile SHALL do nothing. "Manage Profiles…" SHALL open the Profiles page.

#### Scenario: Switching from the sidebar

- **WHEN** the user picks "work" in the switcher while "default" is shown
- **THEN** "work" is made the active profile and the chat lists the threads of "work"

### Requirement: Profiles page on macOS

On macOS the sidebar SHALL have a Profiles destination under Schedules, opening a page with the toolbar title "Profiles", the subtitle "N profiles on <server host>" and a New Profile button. The page SHALL list the profiles in a 220 point column (avatar, name, description) and show the selected one's home: its name, its home directory, and a card of what it holds (Skills, Memory, Messaging, Plugins, MCP servers, Helper models), each with a count and opening the screen that manages it, scoped to that profile where the screen supports one. Counts SHALL be read when a profile is selected; a count that cannot be read SHALL show nothing rather than 0. Memory SHALL count the profile's memory entries, read with `GET /api/learning/graph?profile=<name>` (nodes of `kind: memory`), and SHALL open the Memory screen for that profile. Messaging SHALL count the platforms switched on in that profile, read with `GET /api/messaging/platforms?profile=<name>`, and SHALL open the Messaging screen for that profile. Plugins SHALL count the plugins switched on in that profile, read with `GET /api/dashboard/plugins/hub?profile=<name>`, and SHALL open the Plugins screen for that profile. A footnote SHALL say that everything listed lives in the profile's home directory, that chats, schedules, memory and API keys are per profile too, and that Kanban and sign-in are shared.

The per-profile management entries of the chat sidebar (Profiles, Skills, Memory, Messaging, Plugins, MCP servers, Helper models) SHALL not be shown on macOS; other platforms SHALL keep them.

#### Scenario: Counts of another profile

- **WHEN** the user selects "work" on the Profiles page and its helper models cannot be read
- **THEN** Skills and MCP servers show their counts, Helper models shows none, and Messaging and Plugins count what is switched on in "work"

#### Scenario: Memory of the selected profile

- **WHEN** the user selects "work", whose graph lists three memory nodes, and clicks Memory
- **THEN** the Memory row, directly after Skills, shows 3, and the Memory screen opens on "work"

#### Scenario: Memory count unreadable

- **WHEN** the graph request for the selected profile fails
- **THEN** the Memory row shows no count and still opens the Memory screen

### Requirement: Creating a profile

The system SHALL let the user create a profile from the Mac switcher's "New Profile…" or the Profiles page's New Profile button: a dialog asks for a name (letters, digits, `-` and `_`, starting with a letter or digit) and an optional description, and Create sends `POST /api/profiles` with them. The profile list SHALL be read again afterwards. A refusal SHALL be reported as "Could not create the profile", followed by the dashboard's explanation when it gave one.

#### Scenario: Name refused

- **WHEN** the dashboard answers that the profile exists
- **THEN** the user is told "Could not create the profile: <detail>" and the list is unchanged

### Requirement: Account footer on macOS

On macOS the bottom of the sidebar SHALL show the signed-in user's initials and name (the server host when the dashboard reports no user) with the server's host, above a hairline. A click SHALL open a menu headed "Signed in to the dashboard" ("Connected to the dashboard" without sign-in) with "Settings… ⌘,", "Connection Details" and, when the server needs sign-in, "Sign Out", which asks "Sign out of the dashboard?" first. Settings… SHALL open a list of the app's settings (Appearance, Notifications, App Lock, About Pocketwing, Change Server) that opens the same dialogs the account menu opens on other platforms.

#### Scenario: Settings from the footer

- **WHEN** the user chooses Settings… in the account menu
- **THEN** a Settings list opens, and Appearance… opens the appearance dialog

### Requirement: Changing a profile's default model

The system SHALL let the user change the default model of any listed profile from the Profiles screen, without switching to that profile. It SHALL offer the models of every authenticated provider that profile can use, grouped by provider, with the profile's current model checked, and SHALL say that the default applies to chats started afterwards while open chats keep their model. It SHALL NOT offer a reasoning effort. Saving SHALL send `POST /api/model/set?profile=<name>` with the body `{"scope": "main", "provider": <provider slug>, "model": <model id>}`, so Hermes' expensive-model confirmation applies. When the answer carries `confirm_required: true`, the system SHALL show its `confirm_message` in a confirmation dialog and resend the same body with `confirm_expensive_model: true` only when the user confirms; otherwise nothing is saved and no error is shown. The server answers 400 when the pair is not usable. The route and `GET /api/model/options?profile=` exist in the Hermes version pinned by `HERMES_REF`.

#### Scenario: Opening the picker

- **WHEN** the user taps "Change default model" on a profile row
- **THEN** the models are loaded with `GET /api/model/options?profile=<name>` and a picker titled "Default model" opens with that profile's current model checked, a note that new chats use it, and no effort levels

#### Scenario: Saving a new default

- **WHEN** the user picks `gpt-5` under the provider `openrouter` for the profile `work`
- **THEN** the picker closes, `POST /api/model/set?profile=work` is sent with `{"scope": "main", "provider": "openrouter", "model": "gpt-5"}`, the profile list reloads, and a message says new chats in that profile use `gpt-5`

#### Scenario: Expensive model confirmed

- **WHEN** the server answers `{"ok": false, "confirm_required": true, "confirm_message": "…"}` and the user confirms the dialog showing the message
- **THEN** the same request is sent again with `confirm_expensive_model: true`, and the list reloads and the message names the new default once it is accepted

#### Scenario: Expensive model declined

- **WHEN** the server answers `confirm_required: true` and the user cancels the dialog
- **THEN** nothing further is sent, the row keeps its old model, and no error is shown

#### Scenario: Picking the current model

- **WHEN** the user picks the model that is already the profile's default
- **THEN** nothing is sent

#### Scenario: Save refused

- **WHEN** the server refuses the change
- **THEN** the user is told "Could not change the default model" and the row keeps its old model

#### Scenario: Models unavailable

- **WHEN** the model list cannot be loaded or offers no model
- **THEN** no picker opens and the user is told "Could not load models"

#### Scenario: Active profile and chat unchanged

- **WHEN** the default model of a profile is changed
- **THEN** the active profile and the profile shown in the chat stay as they were

### Requirement: Messaging terminology

The system SHALL label generic messaging-platform management as “Messaging” and reserve the unqualified destination “Bots” for Bot Mode agents. Platform-specific bot names and credential labels SHALL remain accurate.

#### Scenario: Messaging entry explains its purpose

- **WHEN** the user opens Messaging
- **THEN** the screen explains “Connect Hermes to Telegram, Discord, and other messaging platforms.”
- **AND** existing setup and Telegram pairing continue to use `/api/messaging/platforms` and `/api/messaging/telegram/onboarding/*`, with their existing response shapes and no increase in the minimum supported Hermes version
