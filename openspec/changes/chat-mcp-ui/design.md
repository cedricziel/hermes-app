# Design

## Context

See `proposal.md` for the why and `specs/chat-mcp-ui/spec.md` for the contract. A tool call is one
`ToolCall` in a `kKindToolGroup` custom message; the opened card's body comes from
`ToolBodyRegistry.standardToolBodyEntries` (`lib/src/chat/widgets/tool_call_bodies.dart`), whose
entries name tools, then the structured `ui` part predicate, then the rows fallback. The artifact
viewer (`lib/src/chat/artifacts/artifact_viewer.dart`) already opens on source and loads its
sandboxed preview (`artifact_preview.dart`, `artifact_preview_policy.dart`) only on an explicit
Preview tap. The JSON body is `ToolValuePanel` (`tool_value_view.dart`), the image tile is
`ToolImageTile` (`tool_image_tile.dart`), and `claimedPixels` (`tool_image_loader.dart`) is the
existing header-only image size check.

## Goals / Non-Goals

**Goals:**

- One pure model and one strict parser for a CallToolResult, independent of Flutter.
- One view per content item, each reusing an existing building block where one exists.
- The MCP body as one tool body entry, so precedence is the registry's existing rule.
- Caps that bound what layout sees, and an explicit omission count.

**Non-Goals:**

- Any MCP-UI RPC, a resource fetch, a second web view or a new preview policy.
- A resource store or a cache: an image lives in the model for as long as the card does.
- Changing the artifact viewer or the sandbox it already uses.

## Decisions

- **Model and parser in `lib/src/chat/parts/mcp/mcp_content.dart`.** A sealed `McpContentItem`
  (`McpTextItem`, `McpImageItem`, `McpAppItem`, `McpJsonItem`, `McpResourceItem`,
  `McpUnsupportedItem`) and an `McpContentResult` that carries the items, an omission count and the
  `isError` flag. `parseMcpContent(Object? json)` is pure and returns null when nothing MCP-like is
  there. Alternative: parse in the widget — rejected because caps, base64 and precedence would be
  untestable without a widget tree.
- **Finding the CallToolResult.** The parser accepts the result object itself, its `result` or its
  `structuredContent`, and the `result.structuredContent` pair, at most two levels deep; the first
  object with a `content` array wins. A `content` array becomes an MCP result only when one of its
  items has a known `type` (`text`, `image`, `resource`) or the same object carries `isError` or
  `structuredContent`. This keeps an ordinary result whose `content` is a list of something else on
  the generic body. Alternative: accept any `content` array — rejected, it would swallow unrelated
  results.
- **Caps beside the parser**: `kMcpMaxContentItems` (20), `kMcpMaxTextLength` (2 MB of UTF-16 code
  units), `kMcpMaxJsonLength` (200 KB) and `kMcpMaxImageBytes` (5 MB encoded, the only image refusal
  the parse makes). An item over one of them is not repaired or truncated: it is dropped and
  counted, and the view draws a plural note. Alternative: truncate a long text — rejected, a
  truncated document is a wrong document, and the omission note is honest. An item malformed in
  another way (a text without its text, an image without data or with a non-image MIME type, a
  resource without its object or without the text or blob its MIME type needs, an entry that is not
  an object, JSON or a blob that does not decode) is not dropped: it draws the generic one-line
  entry.
- **Base64, once, in the view.** A data string is rejected on its encoded length before any decode
  (a 5 MB image cannot be encoded in more than about 6.7 MB). The model keeps only that base64 text,
  which the tool result already holds; the mounted image widget calls `decodeMcpImage` (whitespace
  stripped, `base64Decode` in a `try`, then the view's own refusals: `kMcpMaxImageBytes` 5 MB
  decoded and `kMcpMaxImagePixels` 25 million through `claimedPixels`, plus a missing header) while
  it is on screen and drops the bytes and their frames when the card closes. An image it refuses
  draws the one-line couldn't-load note and is not counted as omitted. A collapsed card
  therefore decodes nothing, and up to 20 images cannot keep 100 MB alive for the life of a chat.
  Opening the card does decode every image it shows, so a result with 20 images has a bounded peak
  of about 100 MB while the card is open, not the at-rest figure; closing it drops them again.
  The parse itself is still cached per `ToolCall` in an `Expando`, so opening a card again does not
  re-read the result.
- **JSON is bounded before it is decoded.** `jsonNestingDepth` (already used by the JSON tree)
  refuses a resource nested deeper than `kToolJsonTreeMaxDepth`, because `jsonDecode` overflows the
  stack — a `StackOverflowError`, not a `FormatException` — on the tens of thousands of nested
  arrays a 200 KB payload can hold. The decode and pretty-print also catch `StackOverflowError` as
  a belt. The result is the generic one-line entry, stored like any other parse, so a rebuild does
  not repeat it.
- **Addresses go through `PageLink`.** A resource's MIME-less label and a `ui://` card's address
  are read with `PageLink.parse` and use only its safe text: a web address with credentials is its
  own address without them (host and path kept), another scheme with credentials loses them, and an
  address `PageLink` cannot read (a second `@` in the authority) yields nothing — no raw fallback.
  A hostile `https://user:secret@host/x` therefore never reaches the "Unsupported content" line or
  the copy button.
- **One body entry.** `ToolBodyEntry(build: McpContentView.of)` sits after the structured part
  entry and before the rows fallback, with no predicate of its own: `of` returns null when the
  result is not an MCP one, so the registry moves on. Named views above keep their own result.
  This is the same placement rule the structured part already uses, so a tool with a body of its
  own is never taken over.
- **Views in `lib/src/chat/parts/mcp/widgets/`.** `McpContentView` is a plain model widget
  (`McpContentResult`, no controller) that draws the items in order: `SelectableText` for text
  (bounded and scrolling), `ToolImageTile` with a `MemoryImage` for an image, `McpAppCard` for
  HTML, `ToolValuePanel(language: 'json')` for JSON, `McpResourceCard` for a `ui://` resource and a
  one-line row for anything else. An `isError` result draws the existing `CodeNoteView` error line
  above its items.
- **The app card opens the existing viewer.** `McpAppCard` builds one `Artifact`
  (`ArtifactKind.html`, the HTML as body, the resource's title or the localized fallback) and pushes
  `ArtifactViewer(versions: [artifact], initialIndex: 0)`, whose `initiallyPreviewing` stays false.
  No new route, no new host, no new policy.
- **No fetch, no leak.** Nothing in the ingress or the views uses an HTTP client or an address
  opener. The URI and titles are drawn through `wellFormedText`/`safePathText`. The only signal is
  the breadcrumb `chat.mcp.rendered` with `items`, `omitted` and `error` counts, read through
  `Breadcrumbs` with `Breadcrumbs.none` fallback, recorded once per result: an `Expando` marks the
  result object the cached parse handed out, so a card the list remounts does not count it again.

## Risks / Trade-offs

- A 2 MB text is accepted but drawn by a scrolling text block; a very large text still costs
  layout (about 5 s for one 2 MB item at 320 pt with 2x text, measured). The 2 MB per-item cap is
  the memory guard, the card is opened on purpose, and several such items in one result add up;
  a smaller display budget is a follow-up rather than a silent truncation now.
- Only bitmap formats whose header states a size (PNG, GIF, JPEG, WebP) render as tiles; an SVG or
  other `image/*` payload is kept as an item and its place draws the one-line couldn't-load note
  when the view cannot decode it, so it is not counted as omitted. An SVG preview would need a
  second sandbox use; it can follow when one is asked for.
- The app card's artifact is a local model, so the viewer's Copy and Save write exactly the HTML
  the server sent, as the artifact feature already does for a fenced block.

## Migration Plan

None. No data, route, schema or setting changes; an older server that sends no CallToolResult is
unaffected.

## Open Questions

None.
