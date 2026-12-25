## ADDED Requirements

### Requirement: App name

The app SHALL call itself "Pocketwing" wherever the system or the app shows the
app's own name. It SHALL use "Hermes" only for the agent and the server it
connects to.

#### Scenario: Name under the icon

- **WHEN** the app is installed on any supported platform
- **THEN** the system shows it as "Pocketwing"

#### Scenario: Updating from the old name

- **WHEN** a user updates an installed app that was called Hermes
- **THEN** they stay signed in and keep their settings and widgets

### Requirement: Non-affiliation notice

The About dialog and the server-setup screen SHALL state, in the app's language,
that the app is independent, that it is not affiliated with or endorsed by Nous
Research, and that it works with a Hermes Agent server the user runs.

#### Scenario: Notice in the About dialog

- **WHEN** the About dialog opens
- **THEN** it shows the notice below its rows

#### Scenario: Notice before connecting

- **WHEN** the server-setup screen opens on a first launch
- **THEN** it shows the notice
