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

**The policy is a Content-Security-Policy injected into the document.** `default-src 'none'` plus
`script-src 'unsafe-inline'` and `style-src 'unsafe-inline'` with the allowed networks,
`img-src data: blob:`, `font-src data: https://fonts.gstatic.com`, `media-src data: blob:`,
`connect-src` limited to those networks, `frame-src 'none'`, `object-src 'none'`,
`form-action 'none'`, `base-uri 'none'`. Two consequences stated plainly: inline script is allowed
(a chart is script), and a page can encode some of its own text into a request to an allowed host —
which is why previews are opt-in and labelled. A policy the artifact itself carries only makes ours
stricter, since policies intersect. The `sandbox` directive is ignored in a meta tag, so isolation
rests on the null origin (`loadHtmlString` with no base URL), no bridge, no file access and a store
that is cleared.

**Injection wraps, it does not patch.** If the text has a `<head>` the meta goes first inside it; if
it has `<html>` but no head, a head is added; otherwise the text is wrapped in
`<!DOCTYPE html><html><head>…</head><body>…</body></html>`. SVG is wrapped the same way and inlined,
so its scripts behave like a page's. The wrapper also sets a neutral background and margins so a
bare artifact fills the viewer.

**Navigation is refused, links are offered.** `onNavigationRequest` returns
`NavigationDecision.prevent` for everything after the initial load; for an `http`/`https` URL the
viewer shows a bar with "Open in browser" via the existing `url_launcher` use. This also stops meta
refreshes and script-driven `location` changes.

**Failures are coarse on purpose.** The engine does not report a blocked sub-resource to Dart, so
the viewer shows a static "some content may not load" line while a preview is up, and reports only
`load_error` (main-frame `onWebResourceError`) and `empty`. Adding a JavaScript channel just to
count violations would hand the page a bridge, which costs more than the signal is worth.

**Platform gate by target platform, not by try/catch.** Android, iOS and macOS are supported;
Windows and Linux show Source with a note. The gate is a pure function taking the platform, so it is
tested without a device, and `debugDefaultTargetPlatformOverride` covers the widget tests.

**A host interface keeps the tests off the engine.** `ArtifactPreviewHost` owns create/load/destroy
and reports ready, blocked-navigation and failed; the real host is a thin `webview_flutter` wrapper,
and the state machine (loading → ready | failed | unsupported, retry, teardown) is tested against a
fake. The real wrapper is proven by `verify-in-app`, not by unit tests, which cannot run a web
engine.

**Telemetry.** Breadcrumb `artifact.preview_requested` (`kind`) at the tap; log event
`artifact.preview.failed` (`reason` `unsupported` | `load_error` | `empty`, `kind`) from the host's
failure path and the gate. No span: a local render crosses no boundary. No content.

**Invariants.** Privacy: nothing of the artifact or the page reaches a log, breadcrumb, preference
or the surface snapshot; no token, server address, profile or chat id is ever given to the context.
App Lock covers the viewer, and locking destroys the host. Dependency rule: one plugin, chosen for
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
  CSP). → Content is passed as a UTF-8 string with `loadHtmlString`; the three platforms are checked
  by hand in `verify-in-app`, and a load that never reports ready times out to Source.
- **No Windows preview, again.** → Accepted: `webview_flutter` has no Windows implementation, and
  the alternative that has one cannot enforce the policy where it matters.

## Migration Plan

Additive behind a tap; no stored state, no route. Rolling back means reverting this PR, which leaves
the card and viewer from `chat-artifact-cards` intact.

## Open Questions

None blocking. The allowed network list and the load timeout are single consts with tests naming
them.
