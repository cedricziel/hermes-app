# Design

## Context

Chat text renders through `ChatTextMessage` → `BoundedMarkdown`
(`lib/src/widgets/bounded_markdown.dart`), whose `codeBuilder` is the one hook that sees a parsed
fence (`name`, `code`, `closed`) and is called once per block in document order.
`CodeHighlightBudget` already depends on that order and on being told the same block again on every
rebuild. The pinned gateway contract has no artifact concept (`openrpc/HERMES_REF`, `a428f53`), so
nothing can come from the server. See `proposal.md` for why the feature exists.

## Goals / Non-Goals

Goals: fence → card → viewer with source, titles and versions, without touching what copy, read
aloud, export or drag-out do.

Non-goals (design level): executing or rendering artifact content (that is `chat-artifact-preview`),
colouring beyond the existing markdown budget, caching artifacts across rebuilds or launches, and
sanitising the source text (it is shown as text).

## Decisions

**One index per message, and the renderer's own text is the key.** `ArtifactIndex` scans the
message text with a fence scanner that mirrors the plain fence forms `gpt_markdown` accepts (up to
three spaces of indent, ``` or ~~~, a closing fence at least as long as the opener, open at end of
text). `codeBuilder` asks the index for an artifact whose body is byte-identical to the `code` the
renderer handed it, and only when the renderer says the fence is closed; otherwise it renders the
plain code block. Matching on the body rather than on a counted position is what keeps cards when
the renderer draws a suffix of the message (a streaming reply rebuilds only its tail) or when it
accepts a fence form the scanner does not — a blockquote or a list-item fence, for example — where
the cost is a missing card, never a wrong one. A parity test compares the scanner's blocks to the
`codeBuilder` arguments for the forms both understand, as `test/widgets/bounded_markdown_test.dart`
already does for the colour budget.

**Thresholds in one const.** HTML/SVG at ≥ 1,000 characters; any fence at ≥ 60 lines or ≥ 4,000
characters. The desktop uses 48 lines / 3,000 characters for code and 2,000 for SVG; a phone is
denser, so this starts higher. An open fence is never an artifact. An artifact of 60 lines is
therefore no longer syntax-coloured — it is a card, one tap from the source; that is the intended
trade.

**Cards replace the block, never the message.** Detection applies to assistant messages only, so a
user's own pasted fence and the card's "written by the model" premise stay consistent. Read aloud,
copy transcript, drag-out, export and search all read `TextMessage.text`, which is untouched.

**Versions are grouping, not storage.** Artifacts of one message with equal kind and a non-empty
equal title form one artifact with N versions in document order, from the same index; an untitled
artifact is always its own. A later reply that rewrites the
artifact is a second card, and the transcript is the history. No store, no schema, no migration.

**Save goes through the building blocks that already exist.** The source is written to a temp file
in the app cache (name from a slug of the title, extension from the kind), then `FileExport` saves
it from the panel on desktop and `share_plus` shares it by path on iOS and Android; the file is
deleted as soon as the sheet returns, on failure too, and never enters `MediaStore`.

**Telemetry.** Breadcrumb `artifact.opened` and `artifact.source_opened` (`kind`) from the card tap
and the viewer's first build; log events `artifact.copied` (`kind`) from Copy and `artifact.saved`
(`kind`, `how` `save` | `share`) from the save actions, all through `AppEventLogger`. No span:
nothing here crosses a request, socket or native boundary. None of them may carry the title, text,
size, path, version, server, profile or chat id.

**Invariants.** Privacy: no artifact content in telemetry, breadcrumbs, preferences or logs; these
are local temp paths, never server paths, so `safePathText` does not apply. App Lock covers the
viewer. API layering untouched (no call). Dependency rule: no new package. Catalog rule: Widgetbook
use cases before the wiring, per `component-catalog`.

## Risks / Trade-offs

- **A parser difference hides a card.** → Parity test plus the runtime byte-equality check.
- **Scan cost on long replies.** The index is O(text) per build. → One pass, no backtracking, and
  the threshold check short-circuits; measured in the render-cost test next to the budget.
- **A card in place of a 60-line snippet loses colours the user had.** → Intended; the card states
  the size, and one tap shows the coloured source.
- **Temp files on a failed save.** → One temp file per save, deleted in a `finally` whether the
  sheet succeeded, failed or was dismissed; nothing outlives the call.

## Migration Plan

Pure rendering, no stored state, no route: it ships and rolls back with the app version.

## Open Questions

None blocking. Thresholds are expected to move after real replies are seen; they are one const with
a test naming them.
