# Proposal

## Why

Hermes already lets a tool, an MCP server, a plugin or a skill answer with structured data: any tool
result object may carry a `ui` object that describes a card, a few facts, a table, choices, progress
or a link. This app throws that shape away and prints the whole result as raw JSON rows, so the one
answer an agent formats for a person reads worse than its plain text. There is no backend `present`
method to wait for: the payload can arrive today.

## What Changes

- **A typed structured-result model** for six part types (`card`, `facts`, `table`, `options`,
  `progress`, `link`), with one strict parser and hard caps. A part is plain data; nothing
  fetches, executes or stores it.
- **A renderer registry**, ordered by part type: one widget per part, and an invalid/none state.
  A builder that declines a part leaves the next entry and the fallback in charge, so a new type
  is one entry.
- **Ingress from tool results**: a completed tool call whose result is an object with a `ui` object
  gets its part rendered under the call in the transcript (assistant replies only). The part
  replaces the generic rows-table body; the raw `ui` JSON is never repeated below it.
- **Unknown or malformed payloads fall back** to today's generic tool card. Nothing throws.
- **Choice parts are a tap, not an action**: tapping an option sends its label through the normal
  composer send path once, and only an accepted send becomes a read-only receipt; a refused send
  leaves the choices. No send path (catalog, a composer that cannot send, App Lock) disables the
  controls and says why.
- **No network to render**: links only open `http`/`https` addresses with no credentials, following
  `PageLink`; nothing is fetched, previewed or drawn from a remote image.
- **Observability**: breadcrumb `chat.part.rendered` with `type` and `outcome` only.
- Localized strings (en, de) and Widgetbook use cases for every type and state.

Non-goals:

- Any new REST route, gateway RPC, backend change or `hermes_api` bump. The ingress is a tool result
  the server already sends.
- Parts written into Hermes' stored messages, a part history, or a part across a reload.
- Remote content: maps, charts, images, video, iframes or HTML. A table is text.
- Rendering parts anywhere but an assistant reply's tool call (not the user's messages, the
  notification body, the surface snapshot, the watch or Spotlight).
- Changing how a tool result without `ui` renders.

## Capabilities

### New Capabilities

- `chat-structured-results`: the payload contract and its caps, the six part types, parsing and
  fallback, where a part is drawn, how a choice is answered, link safety and what is never stored.

### Modified Capabilities

None. A tool result without a valid `ui` object renders exactly as before.

## Impact

- Code: `lib/src/chat/parts/` (models, parser, registry, widgets) and the tool-call ingress in
  `lib/src/chat/widgets/tool_call_group.dart`, `tool_call_card.dart` and `tool_call_bodies.dart`;
  `ChatThreadView`/`ChatScreen` pass the send callback and choice receipts; strings in
  `lib/l10n/arb/app_en.arb` and `app_de.arb`; Widgetbook use cases in `widgetbook/`.
- Dependencies: none. Plain Flutter widgets and the existing `PageLink` rules.
- Platforms: all five and watchOS — no native change, no entitlement, manifest or Xcode change.
- Security and privacy: a `ui` payload is untrusted server/tool output. It is rendered as text
  only; no HTML is interpreted and no address is fetched. A link is shown as its host and only an
  `http`/`https` address without credentials opens. No title, body, label, URL or id reaches a
  breadcrumb, span, log or preference. A chosen option is sent as a normal prompt; nothing is sent
  without a tap.
- Observability: breadcrumb `chat.part.rendered` (`type`: the fixed part type, or `unknown`;
  `outcome`: `rendered` | `fallback` | `invalid`), recorded once per call when it first reaches a
  slot. No content, no id. No span: nothing crosses a boundary or takes time.
- Delivery: one PR, `feat(chat): structured tool result parts`.
