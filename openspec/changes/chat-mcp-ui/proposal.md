# Proposal

## Why

An MCP server answers a tool call with a CallToolResult: a `content` list of text, images and
resources. Hermes passes it on unchanged, and the app prints the whole thing as raw JSON in the
tool card, so the text an MCP server wrote for a person, the image it returned and the HTML app it
ships read worse than plain text. There is no MCP-UI RPC to hook into and nothing to wait for on
the server: the tool result is the ingress, and it can arrive today.

## What Changes

- **An MCP content ingress**: a tool result that is a CallToolResult (a map with a `content` list,
  or a nested `result`/`structuredContent` that holds one, possibly with `isError`) is read into a
  small, typed model.
- **One view per item**: text as bounded plain text (never Markdown), an image as a tile decoded in
  memory, an HTML resource as an app card that opens the existing artifact viewer (source first,
  the existing sandboxed preview only after an explicit Preview tap), a JSON resource through the
  existing JSON body, an unavailable `ui://` resource as a copy-only card, and a generic one-line
  entry for anything else.
- **Hard caps**: 20 items, 2 MB of text or HTML, 5 MB of decoded image, 200 KB of JSON; anything
  over is omitted and a localized note says how many.
- **Ingress precedence**: the MCP body is a tool body entry after every named tool view and the
  structured `ui` part entry, before the rows fallback. A Hermes tool with a body of its own keeps
  it.
- **No network**: nothing an MCP result names is fetched. HTML only runs inside the existing
  preview sandbox, after a tap.
- **No storage**: no content, URI, title, image data or base64 reaches preferences, a log, a span,
  a breadcrumb, the surface snapshot, notifications, the watch or Spotlight.
- Localized strings (en, de) and Widgetbook use cases for every item and state.

Non-goals:

- Any MCP-UI RPC, backend change, `hermes_api` bump or pinned-Hermes change.
- Fetching a `ui://` resource, a server URL or any other address.
- A second web view, a new sandbox or new preview policy code.
- Rendering MCP results outside the opened tool card (not the notification, the snapshot, the
  watch or Spotlight).

## Capabilities

### New Capabilities

- `chat-mcp-ui`: the CallToolResult shapes the app reads, one view per content item, caps and
  omission, ingress precedence, the security and privacy limits, and what is observed.

### Modified Capabilities

None. A tool result without an MCP CallToolResult renders exactly as before.

## Impact

- Code: `lib/src/chat/parts/mcp/` (model, parser, ingress, views), one entry in
  `lib/src/chat/widgets/tool_call_bodies.dart`; strings in `lib/l10n/arb/app_en.arb` and
  `app_de.arb`; Widgetbook use cases in `widgetbook/`.
- Dependencies: none. The existing artifact viewer, preview sandbox, JSON body and image tile are
  reused.
- Platforms: all five and watchOS — no native change, entitlement, manifest or Xcode change. A
  platform with no sandboxed web view shows the app's source, as the artifact viewer already does.
- Security and privacy: a CallToolResult is untrusted server and tool output. Its text is drawn as
  text, its image is decoded in memory within a pixel and byte cap, its HTML is only ever loaded by
  the existing sandbox and only after a tap, and nothing it names is fetched. No content, URI,
  title, image data or base64 reaches a breadcrumb, span, log or preference.
- Observability: breadcrumb `chat.mcp.rendered` with `items`, `omitted` and `error` only, once per
  result. No span: nothing crosses a boundary or takes time.
- Delivery: one PR, `feat(chat): render MCP tool results`.
