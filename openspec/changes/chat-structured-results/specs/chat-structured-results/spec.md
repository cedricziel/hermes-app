# Spec Delta

## Purpose

Turns a structured `ui` object that a tool result already carries into a small, typed piece of chat
UI (a card, facts, a table, choices, progress or a link) instead of raw JSON, with a safe fallback.

## ADDED Requirements

### Requirement: Structured result payload

A tool result MAY carry a `ui` object; the app SHALL accept one whose `type` is `card`, `facts`,
`table`, `options`, `progress` or `link`. Every key other than `type` is optional, and no field is
HTML or markup.

#### Scenario: A missing key is not an error

- **WHEN** a tool result carries `{"ui":{"type":"facts"}}`
- **THEN** the result is a facts part with no rows

### Requirement: Card part fields

The app SHALL read a `card` part's `title`, `body`, `facts` (at most 20 `{label, value}` objects)
and `link` (`{url, title}`) when they are present.

#### Scenario: A complete card is accepted

- **WHEN** a tool result carries `{"ui":{"type":"card","title":"Build","body":"Green","facts":[{"label":"Branch","value":"main"}]}}`
- **THEN** the result is a card part with that title, body and one fact

### Requirement: Facts part fields

The app SHALL read a `facts` part's `rows`, at most 20 `{label, value}` objects, in order.

#### Scenario: Facts are read in order

- **WHEN** a facts part holds two rows, "Branch: main" then "Commit: 4f2a"
- **THEN** both rows are shown in that order

### Requirement: Table part fields

The app SHALL read a `table` part's `columns` (at most 8 strings) and `rows` (at most 100 lists,
each of at most 8 strings).

#### Scenario: A large table is bounded

- **WHEN** a table holds 100 rows of 2,000-character cells
- **THEN** it draws 50 rows with a way to show the rest and no cell paints all 2,000 characters

#### Scenario: A table with a header and one row

- **WHEN** a table part names the columns "Name" and "Status" and one row "build" and "green"
- **THEN** the table is shown with that header and row

### Requirement: Options part fields

The app SHALL read an `options` part's `prompt` and `options`, at most 20 `{id, label, description}`
objects.

#### Scenario: Options are listed with their labels

- **WHEN** an options part holds two options labelled "Retry" and "Skip"
- **THEN** both labels are offered as choices

### Requirement: Progress part fields

The app SHALL read a `progress` part's `label`, `percent` (0–100) and `steps` (at most 12
`{label, state}` objects, state `done`, `active` or `pending`).

#### Scenario: Progress shows a percentage and its steps

- **WHEN** a progress part holds `percent` 40 and one step "Fetch" in state `done`
- **THEN** the part shows 40 percent and that step as done

### Requirement: Link part fields

The app SHALL read a `link` part's `url`, `title` and `description`.

#### Scenario: A link names its target

- **WHEN** a link part holds the URL `https://example.com/build` and the title "Builds"
- **THEN** the part shows "Builds" and its host, and opens the address on a tap

### Requirement: Strict parsing and caps

The app SHALL reject a part that breaks the contract instead of repairing it: a wrong JSON type, a
string over 2,000 characters, a list over its cap, a non-finite `percent` or one outside 0–100, a
row that is not a list of strings, or an unknown `type`. A rejected part SHALL NOT render and SHALL
leave the tool card as it was.

#### Scenario: A non-finite percent is rejected

- **WHEN** a progress part's `percent` is NaN or an infinity
- **THEN** no part is rendered and the tool result falls back to the generic card

#### Scenario: An over-cap list is rejected

- **WHEN** a table names 9 columns or 101 rows
- **THEN** no part is rendered and the tool result falls back to the generic card

#### Scenario: A string over the cap is rejected

- **WHEN** a card's body is 2,001 characters long
- **THEN** no part is rendered and the tool result falls back to the generic card

#### Scenario: An unknown type is rejected

- **WHEN** `ui.type` is `chart`
- **THEN** no part is rendered and the tool result falls back to the generic card

### Requirement: Part placement in a reply

For an assistant reply, a tool call that completed without an error and whose result object holds
a valid `ui` part SHALL show that part directly under the call, inside the reply's tool-call run.
The part SHALL take the place of the generic rows-table body only. The `ui` JSON SHALL NOT also be
printed raw. A call that failed, was cancelled or is still running SHALL show no part.

#### Scenario: Part under a completed call

- **WHEN** an assistant reply's completed tool call returns a valid `link` part
- **THEN** the link part is drawn under that call and no rows table is drawn for it

#### Scenario: No part for a failed call

- **WHEN** a tool call has an error status and its result holds a valid `card` part
- **THEN** no part is drawn for that call

### Requirement: A named tool keeps its own view

A tool with a view of its own (a terminal command, a web search, a page, a file, a memory) SHALL keep
that view and its real result in the card when the result also carries a valid part, a memory
warning included.

#### Scenario: A named tool keeps its own view

- **WHEN** a `terminal` result carries a valid `ui` part and its command output
- **THEN** the part is drawn under the call and the card still shows the terminal result

### Requirement: Fallback to the generic tool card

A tool result without a `ui` object, or with one that is not a valid part, SHALL render exactly as
it does today. Parsing, rendering or a declined renderer SHALL never throw or take the app down; an
invalid part SHALL end in the generic tool card.

#### Scenario: Malformed payload keeps the raw result

- **WHEN** a tool result carries `{"ui":{"type":"table","columns":"nope"}}`
- **THEN** the card shows its generic input and result and no exception is reported

### Requirement: Choices are answered by one tap on a normal send

An options part SHALL offer a control per option. A tap SHALL send that option's `label` through the
chat's normal send path once and SHALL NOT use a bespoke request. Nothing SHALL be sent without a
tap, and nothing SHALL be resent. The part SHALL show the choice read-only only after the chat
accepted the message; a refused send SHALL leave the choices in place, and while a send is in
flight a second tap SHALL send nothing. After an accepted choice the part SHALL NOT offer the
controls again.

#### Scenario: Choosing an option sends its label

- **WHEN** the user taps an option labelled "Retry the build"
- **THEN** one message with the text "Retry the build" is sent through the chat's send callback

#### Scenario: A refused send leaves the choices

- **WHEN** the chat refuses the option's label (nothing was sent)
- **THEN** the choices stay and the part shows no receipt

#### Scenario: An answered part is a receipt

- **WHEN** an option was chosen
- **THEN** the part shows that label read-only with no option controls

### Requirement: An accepted choice is a receipt

An accepted choice's receipt SHALL survive the row being rebuilt while the send is still on its
way back.

#### Scenario: A receipt survives a rebuild

- **WHEN** the row is rebuilt while the accepted send is still on its way back
- **THEN** the rebuilt part starts read-only and offers no second send

### Requirement: A slash-labelled choice is not sent

An option whose label reads as a slash command SHALL be shown unsendable with its reason on every
surface, since it would run a command instead of sending a message.

#### Scenario: A slash-labelled option is not sent

- **WHEN** an option's label is `/undo`
- **THEN** its control is off, the part says it cannot be sent as a message, and no prompt goes out

### Requirement: A choice leaves the composer alone

A choice SHALL NOT clear the composer's draft and SHALL NOT carry the draft's attachments, even
when the option's label equals the draft's text.

#### Scenario: A choice leaves the composer alone

- **WHEN** an option labelled "Retry" is chosen while the composer holds the draft "Retry"
- **THEN** the prompt "Retry" is sent once and the draft is still in the composer

### Requirement: Choices are unavailable where nothing can be sent

Where there is no send path (the component catalog, a chat whose composer cannot send, with App
Lock up), an options part SHALL draw its question and options read-only and SHALL say why no choice
is offered.

#### Scenario: No send callback disables the choices

- **WHEN** an options part is built without a send callback
- **THEN** no option control is enabled and a line explains that a choice cannot be sent here

### Requirement: Links are safe and nothing is fetched

A part's link SHALL follow the app's page-link rules: only an `http` or `https` address with a host
and no credentials opens; any other address is shown as inert text and never opened. Rendering a
part SHALL make no network request and SHALL draw no remote image.

#### Scenario: A credentials address never opens

- **WHEN** a link part's URL is `https://user:secret@example.com/path`
- **THEN** the link is not tappable and no part of the credentials is shown

#### Scenario: A non-web scheme never opens

- **WHEN** a link part's URL is `javascript:alert(1)`
- **THEN** the address is inert text and no request is made

### Requirement: Nothing is stored or leaked

A part SHALL live only in the rendered transcript. Its title, body, labels, values, URLs and ids
SHALL NOT be written to preferences, a log, a span or a breadcrumb and SHALL NOT reach the surface
snapshot, notifications, the Lock Screen, the watch, Spotlight or App Intents. Nothing SHALL be
persisted, and a choice receipt SHALL be dropped when another chat or profile opens or the screen
closes; a chat list re-read of the same chat SHALL keep it.

#### Scenario: A re-read reply needs no part storage

- **WHEN** a chat with a part is reloaded from the server
- **THEN** the part is rebuilt from the tool result alone or not at all

### Requirement: Observability

The app SHALL record the breadcrumb `chat.part.rendered` once per tool call when its result first
reaches a part slot, with `type` (the part type, or `unknown`) and `outcome`
(`rendered`, `fallback` or `invalid`). It SHALL carry no title, body, label, URL, id, profile or
server. It SHALL record no span.

#### Scenario: A rendered part is observed without content

- **WHEN** a valid `table` part renders
- **THEN** one breadcrumb `chat.part.rendered` carries `type: table`, `outcome: rendered` and no
  cell text

### Requirement: Localized labels

Every visible label of a part SHALL come from the app's localized strings, in English and German.
No English text SHALL be written in the widgets.

#### Scenario: German part chrome

- **WHEN** the app runs in German and an options part shows its unavailable line
- **THEN** that line is German

### Requirement: Backend contract and compatibility

The ingress SHALL use only the tool result object Hermes already returns with a tool call
(`ui` object). It SHALL add no route, gateway RPC or request, and SHALL work with any server that
returns tool results; a server or tool that sends no `ui` object is unaffected. No minimum Hermes
version beyond the pinned one is required.

#### Scenario: A server without parts

- **WHEN** a tool result has no `ui` object
- **THEN** the transcript renders as before and no request is made
