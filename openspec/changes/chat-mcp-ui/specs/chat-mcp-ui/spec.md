# Spec Delta

## Purpose

Turns the CallToolResult an MCP server returns into small, typed pieces of chat UI inside an opened
tool card, with a safe fallback to the generic result.

## ADDED Requirements

### Requirement: MCP result ingress

The app SHALL read an MCP CallToolResult from a completed tool result whose JSON is an object with
a `content` array, or an object whose `result` or `structuredContent` holds one, at most two levels
deep. The result's `isError` flag SHALL be read when it is `true`.

#### Scenario: A direct CallToolResult

- **WHEN** a completed tool call returns `{"content":[{"type":"text","text":"Done"}]}`
- **THEN** the card shows that text and no raw JSON

#### Scenario: A nested CallToolResult

- **WHEN** a completed tool call returns `{"result":{"content":[{"type":"text","text":"Done"}]}}`
- **THEN** the card shows that text

#### Scenario: Another result shape is untouched

- **WHEN** a tool result is an object whose `content` is not an array, or holds no MCP item
- **THEN** the card renders as it did before

### Requirement: Text content

A `text` content item SHALL be shown as plain selectable text. Its text SHALL NOT be rendered as
Markdown or HTML, and a lone surrogate SHALL be drawn as the replacement character, never thrown.

#### Scenario: Markdown stays text

- **WHEN** a text item holds `**bold**` and `<b>bold</b>`
- **THEN** the card draws those characters and no bold or HTML

### Requirement: Image content

An `image` content item SHALL keep its base64 `data` unresolved; only the mounted card SHALL decode
it, in memory, within 5 MB of decoded bytes and the app's image pixel cap. An item whose encoded
form is over the cap SHALL be omitted; one whose base64 or header cannot be read SHALL draw a
one-line couldn't-load note. It SHALL NOT be fetched, and its bytes SHALL be dropped when the card
closes.

#### Scenario: A small image renders

- **WHEN** an image item holds a base64 PNG of 1 × 1 pixels and its card opens
- **THEN** a tile with that picture is drawn with no request

#### Scenario: Malformed base64 is a couldn't-load note

- **WHEN** an image item's `data` is not base64
- **THEN** a one-line note says it could not load, nothing throws and no request is made

#### Scenario: A collapsed card decodes nothing

- **WHEN** a result with an image is parsed while its card is closed
- **THEN** no image bytes are decoded and the parsed model holds no picture

#### Scenario: An image over the pixel cap is refused

- **WHEN** an image header claims 30 megapixels
- **THEN** no picture is drawn

### Requirement: HTML resource is an app card

A `resource` item whose base64-free `mimeType` is `text/html`, including
`text/html;profile=mcp-app`, SHALL be shown as an app card naming the resource. Opening it SHALL
open the existing artifact viewer on the HTML source, and only an explicit Preview tap there SHALL
load the existing sandboxed preview.

#### Scenario: The app opens as source

- **WHEN** the app card is opened
- **THEN** the artifact viewer shows the HTML source and builds no preview

### Requirement: Image and JSON resources

A `resource` item whose `mimeType` is an `image/*` type SHALL be shown as an inline image tile from
its `blob`, within the same caps. One whose `mimeType` is `application/json` SHALL be shown through
the existing JSON text and tree body, within 200 KB.

#### Scenario: A JSON resource is a tree

- **WHEN** a resource holds `application/json` text `{"a":1}`
- **THEN** the card shows the existing JSON body for that object

#### Scenario: Invalid JSON falls back

- **WHEN** an `application/json` resource's text is not JSON
- **THEN** a generic one-line entry names it and nothing throws

#### Scenario: Deeply nested JSON is refused before decoding

- **WHEN** an `application/json` resource nests 40,000 arrays
- **THEN** a generic one-line entry names it, at once, and nothing throws

### Requirement: An unavailable ui resource

A `resource` item whose `uri` starts with `ui://` and that carries no `text` or `blob` SHALL be a
copy-only card naming the URI and saying it cannot be loaded here. The URI SHALL NOT be fetched.
An address SHALL be read through `PageLink`'s rules: a user name or password is never shown or
copied, and an address `PageLink` cannot read SHALL show nothing of itself.

#### Scenario: A ui resource is never fetched

- **WHEN** a resource names `ui://checkout/cart`
- **THEN** the card shows that address, Copy copies it and no request is made

#### Scenario: Credentials are never shown

- **WHEN** a resource names `ui://user:secret@checkout/cart`, an unsupported MIME type names
  `https://user:secret@example.com/report`, or an address holds a second `@`
- **THEN** no label, card or copy text holds a user name or password, the two readable addresses
  still name their host and path, and the unreadable one shows nothing of itself

### Requirement: Unknown content is one line

A content item with an unknown `type`, an item that lacks the body its type needs (an image with
no `data`, a text, HTML or JSON resource with no `text` or `blob`), an entry with a MIME type its
item does not carry (an `image` that is not `image/*`), a resource with an unsupported MIME type, or
an entry that is not an object SHALL be a generic one-line entry. It SHALL NOT crash or hide the
other items.

#### Scenario: An unknown type

- **WHEN** a content item is `{"type":"audio"}`
- **THEN** a generic entry names it and the other items still draw

### Requirement: Caps and omission

The app SHALL show at most 20 content items, at most 2 MB of text or HTML in one item, at most 5 MB
of encoded image and at most 200 KB of JSON. An item the parse refuses — past the item cap, a text
or HTML over 2 MB, a JSON over 200 KB, or an image over 5 MB encoded — SHALL be omitted, and a
localized plural note SHALL count how many were not shown. Any other malformed item SHALL draw a
generic one-line entry and SHALL NOT be counted.

#### Scenario: Twenty-one items

- **WHEN** a CallToolResult holds 21 text items
- **THEN** 20 are drawn and the note says one item was not shown

#### Scenario: Text over the cap

- **WHEN** one text item holds more than 2 MB
- **THEN** it is not drawn and the omission note counts it

### Requirement: A note for an image the view refuses

An image the mounted view cannot draw — malformed base64, a header it cannot read, more than 5 MB
decoded, more than 25 megapixels, or a format it does not decode — SHALL draw the one-line
couldn't-load note in its place. It SHALL NOT be counted as omitted, fetched or thrown on.

#### Scenario: A view-refused image is noted, not counted

- **WHEN** an image item's header claims 30 megapixels
- **THEN** its place shows the couldn't-load note and no omission note is drawn

### Requirement: Precedence in the tool card

The MCP body SHALL be a tool body entry that comes after every named tool view and after the
structured `ui` part entry, and before the rows fallback. A call whose tool has a view of its own
SHALL keep that view.

#### Scenario: A terminal keeps its body

- **WHEN** a `terminal` result also holds an MCP CallToolResult
- **THEN** the card shows the terminal body

#### Scenario: A viewless tool takes the MCP body

- **WHEN** a tool with no view of its own returns a CallToolResult
- **THEN** the card shows the MCP body instead of the rows table

### Requirement: Nothing is fetched and HTML only runs in the sandbox

Rendering a CallToolResult SHALL make no network request. HTML SHALL load only in the existing
artifact preview after an explicit Preview tap, under its existing sandbox, and the app SHALL add
no new web view or preview policy.

#### Scenario: Rendering makes no request

- **WHEN** a CallToolResult with an image and a `ui://` resource is drawn
- **THEN** no HTTP request is made

### Requirement: Nothing is stored or leaked

Content, URIs, titles, image data and base64 SHALL live only in the rendered card. They SHALL NOT
be written to preferences, a log, a span, a breadcrumb, the surface snapshot, a notification, the
Lock Screen, the watch or Spotlight. App Lock SHALL hide a preview as it already does.

#### Scenario: A reload rebuilds or shows nothing

- **WHEN** a chat with an MCP result is reloaded
- **THEN** the card is rebuilt from the tool result alone and nothing was persisted

### Requirement: Observability

The app SHALL record the breadcrumb `chat.mcp.rendered` once per result, however often its card is
remounted, with `items`, `omitted` and `error` only, and no span. No content, URI or title SHALL be
recorded.

#### Scenario: A drawn result is counted

- **WHEN** a result with two items and one omission is drawn
- **THEN** one breadcrumb names two items and one omission and no text

### Requirement: Localized labels

Every visible label SHALL come from the app's localized strings, in English and German. No English
text SHALL be written in the new widgets.

#### Scenario: German chrome

- **WHEN** the app runs in German and a `ui://` resource is drawn
- **THEN** its note is German

### Requirement: Compatibility

The ingress SHALL use only the tool result object Hermes already returns. It SHALL add no route,
gateway RPC or request, require no newer Hermes than the pinned one, and leave a server or tool that
sends no CallToolResult unaffected.

#### Scenario: A server without MCP results

- **WHEN** a tool result is not a CallToolResult
- **THEN** the transcript renders as before and nothing is requested
