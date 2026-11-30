# Tasks

## 1. Model and parser

- [x] 1.1 Write failing parser tests for every item, the nested `result`/`structuredContent` shapes,
      `isError`, every cap boundary, malformed base64, a non-CallToolResult and a lone surrogate.
- [x] 1.2 Add the sealed `McpContentItem` model and `parseMcpContent` with the caps, base64 and
      image-header checks; verify `test/chat/parts/mcp_content_test.dart` passes.
- [x] 1.3 Add the ingress over `ToolCall` (completed calls only, cached per call) and cover it with
      `test/chat/parts/mcp_content_ingress_test.dart`.

## 2. Catalog and widgets

- [x] 2.1 Add the en and de `chatMcp*` keys under the chat area, sorted, with the omission note as
      an ICU plural; run `flutter gen-l10n`.
- [x] 2.2 Build `McpContentView`, `McpAppCard` and `McpResourceCard` with plain models and no
      controller; verify every item and state with widget tests.
- [x] 2.3 Add `widgetbook/mcp_content_use_cases.dart` (text, image, app, JSON, ui resource,
      unsupported, omitted, error, 320/900 and 2x text) and register it in
      `widgetbook/directories.dart`; verify its widgetbook subset.

## 3. Ingress

- [x] 3.1 Add the MCP body entry after the structured part entry and before the rows fallback;
      prove a named tool keeps its body and a viewless tool takes the MCP body.
- [x] 3.2 Prove the screen-level path: a fake tool result with MCP content draws the body and not
      the raw JSON.

## 4. Security, privacy and observability

- [x] 4.1 Prove no request is made for any item and that HTML only loads in the viewer after a tap;
      the app card opens the artifact viewer on source.
- [x] 4.2 Record `chat.mcp.rendered` with counts only, once per result, and prove no content
      appears in it.

## 5. Verification

- [x] 5.1 Run format, analyze, the touched tests, `test/l10n`, `test/architecture` and the
      widgetbook subset; run `npx --yes @fission-ai/openspec@2.1.1 validate chat-mcp-ui --strict`.
- [x] 5.2 Revert three behaviours one at a time and watch the named tests fail; record the output.
- [x] 5.3 Grep `test/`, `widgetbook/` and `integration_test/` for every new ARB key and public
      symbol and run every matching file.
- [x] 5.4 Update `docs/architecture/chat.md` with the MCP ingress and its rules; verify the
      Markdown diff holds only the intended lines.
- [x] 5.5 Commit with Conventional Commits, stage files by name, push `feat/chat-mcp-ui`; do not
      open or merge a PR and do not edit `docs/roadmap.md`.

## 6. Review fixes

- [x] 6.1 Bound JSON nesting with `jsonNestingDepth` before `jsonDecode` and catch
      `StackOverflowError`; the failed parse stays cached, so a rebuild does not repeat it.
- [x] 6.2 Keep an image's base64 in the model and decode it only while the card is mounted, dropping
      the bytes and their frames on dispose.
- [x] 6.3 Read a MIME-less resource label and a `ui://` card address through `PageLink`, so
      credentials are never shown or copied.
- [x] 6.4 Cover the 25 MP pixel cap, the 5 MB decoded cap and the pre-decode encoded cap with tests
      that each bite.
- [x] 6.5 Record `chat.mcp.rendered` once per result, not once per mount.
- [x] 6.6 Record the unbounded text layout cost as a known limit in the design and chat.md.

## 7. Second review fixes

- [x] 7.1 `mcpAddressText` returns only `PageLink`'s safe text: a credentialed web address keeps its
      host and path without the credentials, and an address `PageLink` cannot read (a second `@`)
      yields nothing instead of the raw text.
- [x] 7.2 `PageLink` exposes `hasCredentials`, so a caller can tell a credentialed address of any
      scheme apart; `mcpAddressText` and its card hide an unreadable address and its Copy button.
- [x] 7.3 The 5 MB test pads a valid PNG header, so only the decoded byte cap can refuse it.
- [x] 7.4 The spec, the test and chat.md say a malformed image draws a one-line couldn't-load note,
      as the view does.

## 8. Third review fixes (documentation only)

- [x] 8.1 The caps rule names the parse-time refusals only; a view-refused image draws the
      couldn't-load note and is not counted (spec, chat.md, design).
- [x] 8.2 The design names the body entry without a predicate and gives the mount-time decode
      figure beside the at-rest one.

## 9. Fourth review fixes

- [x] 9.1 The caps rule counts only the parse's own refusals; any other malformed item draws the
      generic line and is not counted.
- [x] 9.2 The design names 5 MB encoded as the parse's image cap and leaves the decoded-byte and
      pixel refusals to the mounted view.
- [x] 9.3 A 30 MP header is covered end to end (parse keeps it, the view notes it, nothing is
      counted), and the failed-image note excludes its child's semantics like the tile.

## 10. Fifth review fixes

- [x] 10.1 The five non-cap malformed shapes (an image with a non-image MIME type or no data, and
      a text/html, image/* or application/json resource with no text or blob) draw the generic
      one-line entry instead of being counted; a blob that is not base64 does the same, while a
      decoded or encoded size over a cap is still omitted.
