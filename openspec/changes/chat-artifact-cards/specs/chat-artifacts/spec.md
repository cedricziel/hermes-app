# Spec Delta

## Purpose

Turns a reply's long HTML, SVG or code fence into a named artifact the user can open and read as
source, instead of a wall of text in the conversation.

## ADDED Requirements

### Requirement: Artifact detection in an assistant reply

A fenced block of an assistant reply SHALL be an artifact when it is an HTML or SVG document of at
least 1,000 characters, or when any block is at least 60 lines or 4,000 characters. A block SHALL
count as an HTML or SVG document when its language is `html`, `htm`, `xhtml` or `svg`, or when its
body starts with `<!DOCTYPE html>`, `<html` or `<svg`. A fence still open at the end of the text
SHALL NOT be an artifact. Every other block, and every block of a user's own message, SHALL render
as a code block exactly as it does today.

#### Scenario: A written page becomes an artifact

- **WHEN** an assistant reply contains a closed `html` fence of 120 lines
- **THEN** the reply shows an artifact card in its place, and not the code

#### Scenario: A small snippet stays code

- **WHEN** an assistant reply contains a closed `html` fence of 8 lines
- **THEN** it renders as a code block, not an artifact

#### Scenario: An unlabelled page is still an artifact

- **WHEN** a closed fence has no language and its body starts with `<!DOCTYPE html>` and is long
  enough
- **THEN** it is an artifact of kind HTML

#### Scenario: A long fence in another language is an artifact

- **WHEN** a closed `dart` fence holds 80 lines
- **THEN** it becomes an artifact with the kind code

#### Scenario: A streaming fence stays code

- **WHEN** the last fence of a streaming reply is still open and already over 60 lines
- **THEN** it renders as a code block until the fence closes

#### Scenario: The user's own fence is left alone

- **WHEN** the user sends a message with an 80-line `html` fence
- **THEN** it renders as a code block in their bubble, and no card is offered

### Requirement: The artifact card

The card SHALL show a title, the kind (HTML, SVG or code), the language when it adds something the
kind does not (`htm`, `xhtml` and `xml` add nothing), and its size in lines. The title SHALL come from the document's `<title>`, else its first `<h1>`,
else a leading filename comment, else a fixed name for the kind. The card SHALL be one control with
an accessible label, and Copy SHALL copy the fence's original text unchanged.

#### Scenario: A title comes from the page

- **WHEN** an HTML artifact starts with `<title>Q3 revenue</title>`
- **THEN** the card is titled "Q3 revenue"

#### Scenario: No title is written

- **WHEN** a code artifact has none of `<title>`, `<h1>` or a filename comment
- **THEN** the card shows a fixed name with the kind and language, and opens normally

#### Scenario: Copy keeps the original text

- **WHEN** the user copies from the viewer
- **THEN** the text is the fence's original body, with no card chrome and no re-encoding

### Requirement: The viewer

Opening a card SHALL show a full-screen viewer with the artifact's source, Copy, Save, and Share
where the platform has a system share sheet (iOS and Android), and a close control. The source SHALL be available for every artifact and every platform. Artifacts of
one reply with the same kind and a non-empty equal title SHALL be versions of one artifact: the
viewer SHALL step between them in document order and say which version is shown, and opening a card
SHALL start at that card's version. An artifact with no title SHALL stand alone.

#### Scenario: Source is always reachable

- **WHEN** the user opens any card
- **THEN** the artifact's text is shown as source and can be copied

#### Scenario: Versions of one artifact

- **WHEN** a reply holds three HTML artifacts titled "Dashboard"
- **THEN** each card opens the viewer at its own version, and the viewer says "2 of 3" in the middle

#### Scenario: Save writes the source, not the card

- **WHEN** the user saves an HTML artifact titled "Q3 revenue"
- **THEN** the saved file is the fence's text, named from the title with an `.html` extension

### Requirement: Nothing is stored

A viewer SHALL exist only while it is open: closing it SHALL discard it, and when the connection
ends the app's page closer removes it with every other pushed page. The temp file a Save wrote
SHALL be deleted as soon as the save or share sheet returns. App Lock SHALL cover the viewer like other content. Artifact text, titles, sizes and
paths SHALL NOT be written to a breadcrumb, log event, span, preference or any other record.

#### Scenario: Closing discards the session

- **WHEN** the viewer closes
- **THEN** nothing of the artifact remains stored, and reopening renders it from the message again

#### Scenario: Locking covers the viewer

- **WHEN** App Lock locks while the viewer is open
- **THEN** its source is covered like other content, and nothing of it was persisted

### Requirement: Artifacts are observable without their content

The app SHALL record a breadcrumb when an artifact is opened and when its source is shown, and a log
event when its text is copied, saved or shared, each with fixed names and a kind or method only.
None SHALL carry a title, text, size, path, id, server address or profile name.

#### Scenario: A save is counted

- **WHEN** an artifact is saved
- **THEN** a log event records the kind and the method, and nothing else

### Requirement: Artifacts need no server support

The feature SHALL render artifacts from the reply text the app already receives, using no route,
RPC or field, and SHALL work with every Hermes version the app supports today; this adds no new
minimum version. `MEDIA:` tags, read aloud, copy transcript, drag-out and export SHALL keep the
original message text.

#### Scenario: An older server still shows artifacts

- **WHEN** the connected Hermes has no artifact support of any kind
- **THEN** a reply's large HTML fence still becomes a card, and Copy and read aloud use the text

#### Scenario: Media and artifacts coexist

- **WHEN** a reply holds both `MEDIA:` tags and a large HTML fence
- **THEN** the attachments are unchanged and the fence is a card
