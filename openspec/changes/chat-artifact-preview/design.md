# Design

## Context

`chat-artifact-cards` adds the card and the viewer; this change adds the Preview side of that
viewer. The relevant facts: the app has no web view today, no route serves an artifact, and the
artifact's text is untrusted model output that a remote page may have steered. See `proposal.md`.

## Goals / Non-Goals

Goals: a live view that is useful for charts and layouts, and whose blast radius is one opaque
document that can reach nothing.

Non-goals (design level): serving artifacts over a local HTTP server (a loopback origin would give
the page a real origin and a URL the app must police), intercepting and rewriting sub-resources,
supporting `file://` or remote URLs as artifacts, and persisting a preview between openings.

## Decisions

**`webview_flutter`, not `flutter_inappwebview`.** The sandbox's request policy has to hold on iOS
and macOS, and there only a document-level policy can: the in-app webview plugin's
`shouldInterceptRequest` is Android and Windows only (WKWebView has no hook for http(s)
sub-resources, issue #2507), so its allowlist would silently not exist on the two platforms that
matter most. `webview_flutter` is flutter.dev's, updated in July 2026, covers Android, iOS and macOS
on exactly the engine we need to enforce a CSP, and needs no platform package for this use.

**The policy is a Content-Security-Policy that starts the document.** `default-src 'none'` plus
`script-src 'unsafe-inline'` and `style-src 'unsafe-inline'` with the allowed networks,
`img-src data: blob:`, `font-src data: https://fonts.gstatic.com`, `media-src data: blob:`,
`connect-src` limited to those networks, `frame-src 'none'`, `object-src 'none'`,
`form-action 'none'`, `base-uri 'none'`. Two consequences stated plainly: inline script is allowed
(a chart is script), and a page can encode some of its own text into a request to an allowed host —
which is why previews are opt-in and labelled. A policy the artifact itself carries only makes ours
stricter, since policies intersect. The `sandbox` directive is ignored in a meta tag, so isolation
rests on the null origin (`loadHtmlString` with no base URL), no bridge, no file access and a store
that is cleared.

**The policy is prefixed, never located by searching.** The meta, the viewport and the base style
are put immediately after the artifact's `<!DOCTYPE>` when it has one (so standards mode holds) and
at the very start otherwise; an HTML document is not otherwise rewritten, and an SVG or a fragment
is wrapped. Searching the text for `<head>` was rejected: `<!-- <head> -->` and
`title="<head>"` are ordinary model output, and either would carry the policy inside a comment or
an attribute, leaving the page with no policy at all and no signal. The tests cover both shapes.

**Nothing navigates, not even the first load.** `loadHtmlString` is content, not a navigation, so
`onNavigationRequest` refuses everything, always; an `http`/`https` destination is handed to the
viewer, which offers the system browser. An "allow the first navigation" flag was rejected: inline
script is allowed, so `location.replace(...)` before the page finishes would walk the preview out of
the sandbox. `data:` and `blob:` are refused too, since a new document would not carry the policy.

**Failures are coarse on purpose.** The engine does not report a blocked sub-resource to Dart, so
the viewer shows a static "some content may not load" line while a preview is up, and reports only
`load_error` (main-frame `onWebResourceError`). Adding a JavaScript channel just to
count violations would hand the page a bridge, which costs more than the signal is worth.

**Platform and kind gate, not a try/catch.** Android, iOS and macOS are supported, and only HTML and
SVG artifacts are previewed — a block of source would be parsed as markup, so its `<script>` would
run. Windows, Linux and code artifacts show Source with a note naming the reason. The gate is a pure function taking the platform, so it is
tested without a device, and `debugDefaultTargetPlatformOverride` covers the widget tests.

**Teardown is started by `dispose`, not awaited by it.** `webview_flutter` has no destroy call and
`dispose` is synchronous, so it starts the unload and the clears and returns; the platform view is
released with the widget in the same frame. A retry or a lifecycle restart can therefore overlap a
previous teardown's clears with a freshly loaded page — they only clear the app's web view store, so
the direction of that race is harmless.

**A host interface keeps the tests off the engine.** The viewer creates the host and owns its
lifetime — it disposes it on close, App Lock, leaving the foreground, a switch back to Source, a
failure and Try again — while `ArtifactPreview` only loads the document and reports ready and
failed. That split is what lets the unload happen inside the lifecycle observer, where no frame will
run. The real host is a thin `webview_flutter` wrapper; loading, failure, retry and teardown are
tested against a fake, and the wrapper itself is to be proven by `verify-in-app` (task 5.2, not yet
run).

**Telemetry.** Breadcrumb `artifact.preview_requested` (`kind`) at the tap; log event
`artifact.preview.failed` (`reason` `load_error`, `kind`) from the host's failure path. A refused
sub-resource is not reported: the engine reports nothing for it, and there is no `empty` case — an
artifact is over 1,000 characters by construction. No span: a local render crosses no boundary. No content.

**Invariants.** Privacy: nothing of the artifact or the page reaches a log, breadcrumb, preference
or the surface snapshot; no token, server address, profile or chat id is ever given to the context.
App Lock covers the viewer, and locking unloads the page and releases the host. Dependency rule: one plugin, chosen for
the platform the policy must hold on, and the rejected alternative is recorded here. No API call,
so the API-layering invariant is untouched.

## Risks / Trade-offs

- **A page can exfiltrate its own text to an allowed CDN.** → Opt-in, labelled, never automatic; the
  list is short and can shrink; nothing of the app's is reachable.
- **A phishing form inside a preview.** → No navigation, no form submission (`form-action 'none'`),
  no network beyond the list, full-screen viewer with its own header and a "written by the model"
  line.
- **Some artifacts render incompletely** (a CDN outside the list, a `file://` asset). → Static note,
  Source one tap away; the list grows by editing one const.
- **Web view platform quirks** (Android's `loadData` encoding, WKWebView's null origin handling with
  CSP). → Content is passed as a UTF-8 string with `loadHtmlString`; the three platforms are to be checked
  by hand in `verify-in-app` (task 5.2, not yet run), and a load that never reports ready times out
  to Source.
- **`webview_flutter` has no destroy call.** → Teardown unloads the page with a blank document
  (scripts and timers stop) and clears cache, storage and cookies before the widget goes; the
  platform view is released with it, and the spec says exactly that rather than claiming a
  destruction the plugin cannot perform.
- **No Windows preview, again.** → Accepted: `webview_flutter` has no Windows implementation, and
  the alternative that has one cannot enforce the policy where it matters.

## Migration Plan

Additive behind a tap; no stored state, no route. Rolling back means reverting this PR, which leaves
the card and viewer from `chat-artifact-cards` intact.

## Open Questions

None blocking. The allowed network list and the load timeout are single consts with tests naming
them.
