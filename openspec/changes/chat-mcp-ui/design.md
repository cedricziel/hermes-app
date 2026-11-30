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
  units), `kMcpMaxImageBytes` (5 MB decoded), `kMcpMaxJsonLength` (200 KB) and
  `kMcpMaxImagePixels` (25 million). An over-cap or unusable item is not repaired or truncated: it
  is dropped and counted, and the view draws a plural note. Alternative: truncate a long text —
  rejected, a truncated document is a wrong document, and the omission note is honest.
- **Base64, once.** A data string is rejected on its encoded length before any decode (a 5 MB
  image cannot be encoded in more than about 6.7 MB), whitespace is stripped, `base64Decode` runs
  in a `try`, and `claimedPixels` rejects a payload whose header is not a bitmap with a size or
  claims more than the pixel cap. The decoded bytes are kept on the model, so a rebuild does not
  decode again, and a parse is cached per `ToolCall` in an `Expando` so a card rebuild does not
  decode at all.
- **One body entry.** `ToolBodyEntry(matches: _hasMcpContent, build: McpContentView.of)` sits after
  the structured part entry and before the rows fallback. Named views above keep their own result.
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
  `Breadcrumbs` with `Breadcrumbs.none` fallback, recorded once per result when the view first
  resolves it.

## Risks / Trade-offs

- A 2 MB text is accepted but drawn by a scrolling text block; a very large text still costs
  layout. The 2 MB cap is the guard, and the card is opened on purpose.
- Only bitmap formats whose header states a size (PNG, GIF, JPEG, WebP) render as tiles; an SVG or
  other `image/*` payload is omitted. An SVG preview would need a second sandbox use; it can follow
  when one is asked for.
- The app card's artifact is a local model, so the viewer's Copy and Save write exactly the HTML
  the server sent, as the artifact feature already does for a fenced block.

## Migration Plan

None. No data, route, schema or setting changes; an older server that sends no CallToolResult is
unaffected.

## Open Questions

None.
