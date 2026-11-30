# Spec Delta

## ADDED Requirements

### Requirement: The hint key follows the session source

On macOS, Windows and Linux the system SHALL read, offer and write the app's hint under `platform_hints.desktop`, the key Hermes resolves for a session whose platform is `desktop`. On iOS and Android it SHALL keep `platform_hints.hermes_app`. The prompt SHALL name the key it will write, and every other requirement of this capability SHALL apply unchanged with that key.

#### Scenario: Desktop platform

- **WHEN** the app runs on macOS, Windows or Linux
- **THEN** it reads and writes `platform_hints.desktop` and the prompt names that key

#### Scenario: Mobile platform

- **WHEN** the app runs on iOS or Android
- **THEN** it reads and writes `platform_hints.hermes_app`

#### Scenario: Entry written under the old key

- **WHEN** a desktop platform finds only `platform_hints.hermes_app`
- **THEN** the profile still needs the hint, and the old entry is left as it is

### Requirement: Replacing the built-in desktop hint

Writing `platform_hints.desktop` SHALL replace Hermes' built-in desktop hint for the profile, because that text describes the official Electron app and its `::preview` widgets, which this app does not render. A `platform_hints.desktop` entry holding any other text SHALL be left alone, exactly as an operator's `hermes_app` entry is. The system SHALL keep the write behind the existing prompt, never write it unasked, and the change's documentation SHALL name the shared-profile consequence.

#### Scenario: Built-in hint replaced

- **WHEN** the user accepts the prompt on a desktop platform and the profile had no `desktop` entry
- **THEN** the profile carries this app's text under `platform_hints.desktop`

#### Scenario: Operator's own desktop hint

- **WHEN** `platform_hints.desktop` already holds a text this app did not write
- **THEN** the profile does not need the hint and the app never changes it

#### Scenario: Shared with another desktop renderer

- **WHEN** the same profile is opened in the official Hermes Desktop app or the web dashboard's HTML chat
- **THEN** that renderer reads this app's hint, and the loss of its built-in widget guidance is documented rather than hidden
