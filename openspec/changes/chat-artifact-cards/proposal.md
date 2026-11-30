# Proposal

## Why

A model that produces a dashboard, a chart or a single-page prototype writes it as one long fence,
and the reply becomes hundreds of lines of HTML, CSS and JavaScript that no one reads in a bubble.
Hermes' own desktop app already treats such a fence as an artifact: a compact card that opens in a
viewer. This app renders everything as a code block, so the one kind of output where "produced a
thing" matters most is the least usable. The content is already in the message; nothing
server-side has to change.

## What Changes

- **Artifact detection**, per reply, at render time: a fenced block that is an HTML or SVG document,
  or is large regardless of language, is an artifact. An open fence is not, so a half-written
  document is never mistaken for a finished one. A reply with no artifact renders exactly as today.
- **An artifact card** in the transcript in place of the fence: title, kind (HTML, SVG, code),
  language and size, and one tap to open. It is a single accessible control; Copy still copies the
  original text.
- **A viewer**: a full-screen surface with the artifact's source, Copy, Save, and a close control,
  coloured by the app's existing markdown code pipeline within the same budget. When a reply holds
  several artifacts with the same kind and title, the viewer steps through them ("2 of 3").
- **Grouping, not history**: versions are computed from the one message. Nothing is stored, so the
  transcript stays the only record.

Non-goals:

- A live preview of HTML or SVG. It is its own change (`chat-artifact-preview`), built on this card
  and viewer, because it adds a dependency, a sandbox policy and platform gates that deserve their
  own review.
- A session **Artifacts library** (everything a chat produced: written files, images, delivered
  attachments).
- **Deliverable Mode paths** becoming attachments, and any change to `MEDIA:` tagging.
- Persistent version history, cross-message dedupe, renaming, publishing or sharing by link.
- Rendering HTML anywhere else: the Files page keeps showing it as source.
- Markdown, Mermaid, CSV or chart previews as artifact kinds.
- Any new REST route or gateway RPC, and any change to the pinned Hermes revision.

## Capabilities

### New Capabilities

- `chat-artifacts`: which blocks of a reply are artifacts, the card, the viewer and its source, the
  version grouping, what is never stored, and what the feature must not change.

### Modified Capabilities

None. `chat` keeps its markdown and code-block behaviour; an artifact is a new rendering of a
fence, and a reply without one is untouched.

## Impact

- Code: `lib/src/chat/artifacts/` (a pure index, the card, the viewer), wiring in
  `lib/src/widgets/bounded_markdown.dart` (the `codeBuilder` hook it already owns) and
  `ChatTextMessage`, strings in `lib/l10n/arb/`, Widgetbook use cases. No route, no repository, no
  controller: everything comes from the message text already in hand.
- Dependency: none. The viewer colours source through `HermesCodeBlock`/`val_highlight`, already in
  the tree.
- Platforms: all five and watchOS — plain Flutter widgets. No native change, no build-matrix change.
- Security and privacy: an artifact's text is untrusted model output. It is displayed as text only,
  never executed or fetched, and it is never written to a span, log event, breadcrumb, preference
  or cache. Save writes a temp file in the app cache through the existing `FileExport`/`share_plus`
  path and deletes it as soon as the sheet returns.
- Observability: breadcrumbs `artifact.opened` (`kind`) and `artifact.source_opened` (`kind`); log
  events `artifact.copied` (`kind`) and `artifact.saved` (`kind`, `how`: `save` | `share`). No
  titles, sizes, text, paths, ids, server or profile. No span: nothing here crosses a boundary.
- Delivery: one PR, `feat(chat): artifact cards and viewer`.

## Design pass

For the later Claude Design pass; both surfaces cover every state, light and dark, phone and
desktop width, and long titles.

- Artifact card in a reply - kind icon, title, "HTML · 412 lines · 18 KB", Open. States: title
  missing, derived name, very long title, several cards in one reply, beside a streaming reply.
- Viewer - header (title, kind, version stepper), source with line numbers, Copy, Save, Close.
  States: source too large for colours, App Lock cover, artifact still arriving.
