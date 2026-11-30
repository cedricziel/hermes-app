# Proposal

## Why

`chat-artifact-cards` makes a reply's long HTML, SVG or code fence a card with its source. Source is
the safe view, but a model-written chart, form or prototype is made to be seen, and reading 400
lines of CSS to judge a layout is not reading it. Hermes' desktop app renders these artifacts live;
this change adds the same, deliberately: on the user's tap, in a sandbox, never as page content in
the app.

## What Changes

- **A Preview control** in the artifact viewer (`chat-artifact-cards`), next to Source, on the
  platforms where the app ships a web view it can control: iOS, Android and macOS. Windows and Linux
  show Source with a note saying why.
- **A strict sandbox, enforced by the engine.** The artifact is wrapped in a document whose
  Content-Security-Policy is `default-src 'none'`, with inline scripts and styles allowed and a
  fixed list of script/style networks; every other request is refused by the web engine itself, on
  every platform. The page gets no JavaScript bridge, no file access, no cookies that matter, and a
  null origin.
- **No navigation.** A tap on a link does not move the preview; the viewer offers to open the
  destination in the system browser instead, so a misleading page cannot take the preview over.
- **Nothing loads until asked.** A card appearing in a reply makes no request and starts no web
  view; only the Preview tap does.
- **A failure never costs the content.** An unsupported platform, a load error or an unrenderable
  artifact falls back to Source with the reason, in the same viewer.

Non-goals:

- Rendering HTML anywhere else: the Files page keeps showing it as source.
- Fetching anything for an artifact from the Hermes server, or accepting a URL as an artifact.
- Downloads, uploads, clipboard access, camera/microphone or geolocation from the preview.
- A settings toggle to make previews automatic; they stay opt-in per artifact.
- Any server change.

## Capabilities

### New Capabilities

- `chat-artifact-preview`: when Preview appears, the sandbox and its policy, the platform gate, the
  fallback to Source, the lifetime of a preview, and what a preview may carry into telemetry.

### Modified Capabilities

None. `chat-artifacts` (from `chat-artifact-cards`) keeps its requirements; this adds a control to
its viewer and is specified as its own capability so the two changes stay independently reviewable
and revertable.

## Impact

- Code: `lib/src/chat/artifacts/` (a preview host, a policy that builds the sandboxed document, a
  platform capability check), a Preview control in the existing viewer.
- Dependency: `webview_flutter` (flutter.dev, Android, iOS, macOS). No platform implementation
  package is needed; the platform builds run for this PR.
- Platforms: iOS, Android, macOS get Preview; Windows and Linux keep Source only with a note;
  watchOS untouched. No entitlement: no new capability is requested, because every network request
  the preview might make is refused before it leaves the process.
- Security and privacy: artifact text is untrusted model output. It reaches only a web view that
  shares no cookie, storage, file access or script bridge with the app and never receives the
  session token, server address, profile or chat id. The page's own Content-Security-Policy can only
  make the injected one stricter. Nothing is stored: the preview dies with the viewer, and on close, App Lock
  or backgrounding the page is unloaded and the web view store is cleared.
- Observability: breadcrumb `artifact.preview_requested` (`kind`); log event
  `artifact.preview.failed` (`reason`: `load_error`, `kind`). Blocked
  sub-resource requests are not reported: the engine enforces the policy and reports nothing, so the
  preview chrome carries a static note that some content may not load. No titles, text, paths or
  server details anywhere.
- Delivery: one PR, `feat(chat): sandboxed artifact preview`, on top of `chat-artifact-cards`.

## Design pass

For the later Claude Design pass, covering the viewer's new states in light and dark, phone and
desktop width.

- Preview tab - loading, rendered artifact, "some content may not load" note, unsupported platform
  note, load error with Source, link tapped (open in browser?).
- Viewer header - Source / Preview segmented control, with Preview absent where unsupported.
