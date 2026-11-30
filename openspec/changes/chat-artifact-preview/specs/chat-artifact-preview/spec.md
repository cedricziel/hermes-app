# Spec Delta

## Purpose

Lets the user see an HTML or SVG artifact rendered live, inside a sandbox that cannot reach the app,
the Hermes server or any host outside a fixed list, and never without the user asking for it.

## ADDED Requirements

### Requirement: Preview is opt-in per artifact

The viewer SHALL offer Preview next to Source only for an HTML or SVG artifact on a platform where
the app ships a controllable web view — iOS, Android and macOS — and SHALL NOT load any web content
for a card until the user chooses Preview. A block of source SHALL never be put in a page.
Showing a card, scrolling past it, or opening the viewer on Source SHALL make no request and start no
web view. On Windows and Linux the viewer SHALL show Source with a note that this platform cannot
preview, and no Preview control.

#### Scenario: A card loads nothing by itself

- **WHEN** a reply with an HTML artifact is shown and scrolled through
- **THEN** no web view is created and no request is made for the artifact

#### Scenario: Preview renders on a supported platform

- **WHEN** the user chooses Preview on iOS, Android or macOS
- **THEN** the artifact renders in the viewer and Source stays one tap away

#### Scenario: An unsupported platform says so

- **WHEN** the user opens the viewer on Windows or Linux
- **THEN** Source is shown with a note that preview is unavailable there, and no Preview control is
  offered

#### Scenario: A code artifact is never previewed

- **WHEN** the artifact is a long block of source
- **THEN** no Preview control is offered, Source is shown with a note that only HTML and SVG can be
  previewed, and its text never reaches a web view

### Requirement: The preview is sandboxed

The preview SHALL render only the artifact's own text, in a document the app wraps, whose
Content-Security-Policy is default-deny with these exceptions: inline scripts and styles, and script
and style loading from a fixed list of well-known networks. It SHALL have a null origin, no
JavaScript bridge to the app, no file access, no downloads, and no cookie, cache or storage it keeps
beyond the viewer. The preview SHALL never receive or display the session token, the server address,
the profile or the chat id.

#### Scenario: A page that phones home is refused

- **WHEN** an artifact posts its content to a host outside the allowed list
- **THEN** the engine refuses the request, the page keeps rendering what it has, and the viewer's
  static note covers the possibility

#### Scenario: A chart from an allowed network renders

- **WHEN** an artifact loads a script from an allowed script network
- **THEN** it loads and the chart draws

#### Scenario: The preview cannot reach the server

- **WHEN** an artifact requests anything from the Hermes server
- **THEN** the request is refused like any other host, and no credentials exist in that context to
  send

#### Scenario: No bridge into the app

- **WHEN** an artifact runs script that tries to call the host
- **THEN** no handler exists, and nothing of the app can be reached or changed

### Requirement: The preview never navigates

A tap on a link inside the preview SHALL NOT change what the preview shows. When the link is an
`http` or `https` address the viewer SHALL offer to open it in the system browser; the user's choice
is the only way anything leaves the sandbox.

#### Scenario: A link does not take over the preview

- **WHEN** the user taps a link in the preview
- **THEN** the preview stays on the artifact, and the viewer offers to open the link in the browser

#### Scenario: A redirect is refused too

- **WHEN** the artifact's script or a meta refresh tries to navigate the page
- **THEN** the navigation is refused and the preview keeps showing the artifact

#### Scenario: A link-shaped head does not move the policy

- **WHEN** the artifact starts with a comment or an attribute containing `<head`
- **THEN** the policy is still the first element of the document the preview loads, and appears
  exactly once

### Requirement: A failed preview keeps the content

When the artifact cannot be previewed — a platform without the web view, a block of source, or a
load error in the main frame — the viewer SHALL show Source with a short reason and, where a retry
can help, a way to try again. The artifact SHALL NOT be lost, hidden or reduced by a failed preview.

#### Scenario: A load failure falls back

- **WHEN** the preview fails to load on a supported platform
- **THEN** the viewer switches to Source with the reason, and the card stays usable

### Requirement: A preview lives only with its viewer

Closing the viewer, App Lock locking, the app leaving the foreground, or the chat, profile or server
changing SHALL unload the page — so its scripts and timers stop — release the web view, and clear
the cookies, cache and local storage it used. A window losing focus is not leaving the foreground. No
artifact content SHALL be written to a breadcrumb, log event, span, preference or cache.

#### Scenario: Locking covers and destroys the preview

- **WHEN** App Lock locks while a preview is open
- **THEN** the preview is covered like other content, its web view is destroyed, and reopening the
  viewer starts on Source

#### Scenario: Closing unloads the page and clears the store

- **WHEN** the viewer closes
- **THEN** the page is unloaded, and its cookies, cache and local storage are cleared

### Requirement: Preview failures are observable without content

The app SHALL record a breadcrumb when a preview is requested and a log event when a preview fails,
carrying a kind and a fixed reason only (`load_error`); a request the engine refuses is not
reported, because the engine reports nothing for it, and the tab's standing note covers it. Neither SHALL carry a title, text, size, path, id, server
address or profile name, and blocked sub-resource requests SHALL NOT be reported as separate events.

#### Scenario: A failure is counted once

- **WHEN** a preview stops on a load error
- **THEN** one log event records the reason and the kind, and nothing else

## MODIFIED Requirements

None. The preview adds a control to the viewer specified by `chat-artifacts`; that capability's
requirements are unchanged.
