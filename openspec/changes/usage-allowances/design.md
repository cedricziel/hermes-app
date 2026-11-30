# Design

## Facts: what the server sends

Verified against the pinned gateway contract, `openrpc/hermes-gateway.openrpc.json` (Hermes `a428f53`, 2026-11-27), and the serializers behind it (`tui_gateway/billing_view.py`, `hermes_cli/model_picker_usage.py` at that revision).

### `billing.state`

Read-only, no scope, params `{profile}`. The result is `BillingStateResult`; the app reads these members and ignores the rest (card, auto-reload, monthly cap, tier catalog, dollar usage):

| field                      | type           | meaning                                                                                                                                                                            |
| -------------------------- | -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ok`                       | bool           | `false` only in the serializer's exceptional fallback, with `error`                                                                                                                |
| `logged_in`                | bool           | `false` (Hermes free tier / logged out): no plan usage                                                                                                                             |
| `keep_going_on_credits`    | bool \| null   | the account setting; **null for every plan that is not a usage-window plan, and for a non-admin member** (the server decides who is offered it)                                    |
| `plan_usage`               | object \| null | `null` for every non-window plan, when logged out, and whenever the server has no cached account snapshot                                                                          |
| `plan_usage.kind`          | string         | `usage_window` for a window plan; only that value is drawn                                                                                                                         |
| `plan_usage.plan`          | string \| null | the plan's name, e.g. `Hermes Max`                                                                                                                                                 |
| `plan_usage.gauges`        | list           | one entry per allowance, **in the server's order**                                                                                                                                 |
| `plan_usage.paused_reason` | string \| null | set while included usage is paused; `payment_past_due` means the subscription's payment failed                                                                                     |
| `plan_usage.credits_pay`   | bool \| null   | past a full allowance, does a turn bill top-up credits: `true` (keep going is on **and** a top-up balance is left), `false` (it stops), `null` (an older server that does not say) |
| `error`                    | string \| null | Hermes' own text for a failed read (`str(exc)`, or "could not load … state"); not a machine code |

A gauge (`PlanUsageGauge`):

| field           | type        | meaning                                                                                                                        |
| --------------- | ----------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `label`         | string      | the server's id: `day`, `week`, `month`, `top_tier`, or a new id                                                               |
| `left_fraction` | number      | the **remaining** share, 0 to 1; the bar fills with `1 - left_fraction` (used), as the portal, the CLI and the desktop draw it |
| `style`         | string      | `green` / `yellow` / `red`, the server's own threshold on `left_fraction`                                                      |
| `resets_at_ms`  | int \| null | epoch milliseconds when this allowance refills                                                                                 |
| `scope`         | string      | `all` (a full one stops every paid model) or `top_tier` (only the large models)                                                |
| `title`         | string      | the server's display fallback for an id the client does not know; may be empty                                                 |

### `billing.keep_going_on_credits`

Params `{profile, enabled}`; result `BillingMutationResult`: `{ok, error, message, portal_url, ...}`. `ok: false` with `error: "insufficient_scope"` means the terminal has no `billing:manage` scope yet and the desktop would open a step-up approval; the app does not. An older gateway answers the method-not-found JSON-RPC error (-32601).

### `usage.bars` (not used)

`UsageBar`s of `kind: plan` and `kind: topup` with dollar amounts pre-formatted — the credit side of the account. `usage.bars` and `billing.state.usage` carry them. They are credits, not allowances, and this change does not draw them (proposal's non-goals).

### `GET /api/analytics/usage` (unchanged)

The OpenAPI operation the pinned `hermes_api` client generates for it has an empty response schema, and the handler returns daily token/cost rows only: no allowance, plan or credit field. The chart keeps reading it; allowances come only from the gateway.

## State machine

The allowances live in their own controller beside the chart's `UsageController`, so a failed allowance read never replaces the chart and vice versa.

```
idle ──load()──► loading ──ok(window plan)────────► shown(plan)
                     │        └─ok(no plan)────────► hidden
                     │        └─method not found───► hidden
                     └─failed(offline/refused/unreadable/unauthorized)─► failed
shown(plan) ──toggle(enabled)──► toggling ──ok──► shown(plan, new position)
                                         └─refused──► shown(plan, old position) + error line
```

- **hidden** draws nothing at all; it is the credits plan and the older server, not an error.
- **failed** draws the section with one row that says allowances could not be loaded and a Try again button. It is only drawn while the chart has a report: an unreachable server already has the page's own failure state, and a second copy is noise.
- A plan with no gauges is **shown**, with "No allowances reported".
- Reads are dropped when the page closes or the profile changes (generation counter, as `UsageController` does). A read and a toggle each name the profile the page shows at the moment they leave; a profile change drops an answer that is still on its way and an in-flight toggle's result is ignored.

## Decisions

- **Gateway, not REST.** Allowances exist only on `billing.state`; there is no REST route for them in the pinned client, and adding one is the backend's call, not the app's. The app reuses the shell's gateway socket (`GatewayRequester`, provided by `AppShell` beside `ServerCareController`) instead of opening a second one for one call per page open.
- **The chart stays.** The token and cost chart is local store data and useful on every plan; allowances join it rather than replace it.
- **Used, not remaining.** The server sends the remaining share, every Hermes surface draws used, and "62% used" answers "how much is left" without arithmetic. The bar fills with used.
- **Known ids get app words; everything else is the server's.** `day`/`week`/`month`/`top_tier` are translated in the app (the server's own words there are English CLI copy); a new allowance id needs no app release, it shows its `title`, else its `label`.
- **Absence is "Not reported".** A gauge without `left_fraction` shows no bar and "Not reported" as its value; a gauge without `resets_at_ms` says "Reset time not reported". Nothing is shown as 0%, because 0% used is a claim.
- **A passed instant is said so.** A stale payload can name a reset that is already behind the clock; that reads "Reset time passed", never "Resets soon". Under a minute away is the only "soon".
- **Units come with the locale.** The compact forms ("12m", "5h", "2d 3h") are ARB placeholders per unit (minutes, hours, days, days and hours), so German reads "12 Min.", "5 Std.", "2 Tg. 3 Std.".
- **The read keeps the socket.** Both calls go through `requestKeepingConnection` with a 20 s deadline below the socket's own 30 s one, so a slow billing view fails on its own and never closes the connection a streaming reply shares. A mutation refusal is read from the result's `error` or `code`, and from the JSON-RPC `data` code; the read's text is Hermes' own words.
- **The switch moves on the server's word.** No optimistic flip: the switch shows the value `billing.state` last reported, and moves only after `billing.keep_going_on_credits` answers `ok`. A refusal leaves it where it was, with the reason under it. A lost or unreadable answer is not a refusal: the setting may have landed while the switch cannot show it, so the row says the setting may have changed and to refresh, never that it did not change.
- **A write outranks a read in flight.** The switch is on the page while a read can take up to 20 s; a `billing.state` that left before the write may still carry the old position. The write drops any read already on its way when it leaves (accepted or lost, with the loading flag the dropped read held), so neither an acknowledgement nor a lost-write notice can be overwritten.
- **An accepted change reads again, and outranks the snapshot.** `credits_pay` means keep-going is on **and** a balance is left, so the setting moves it. After an acknowledgement the plan forgets `credits_pay` (an exhausted large-model row says Hermes did not say) and a fresh `billing.state` goes out. Because `billing.state` serves a cached account snapshot (the same one `plan_usage` comes from), that read can still carry the position from before the write: while it disagrees with the acknowledged one, the switch keeps the acknowledged position and `credits_pay` stays unknown, so the switch and the large-model caption never come from two sources. A read the person asks for (Refresh, a pull, Try again) is allowed to correct it.
- **Codes stay on the write path.** `billing.keep_going_on_credits` answers `error`/`code` kinds that the app interprets (`insufficient_scope` → the approval line) and never displays. A read's `billing.state.error` and a JSON-RPC `message` are Hermes' own words and are shown; only an answer with no text falls back to the generic line.
- **Confirmation first.** The setting changes what a full allowance does with the account's money (it spends top-up credits), so it asks: title "Keep going on credits?", one sentence per direction, Cancel is the default and the confirm is not destructive.
- **Offered means offered.** The switch exists exactly when `keep_going_on_credits` is a boolean. A `null` is not "off": the server withholds the setting from non-admins and from credit plans.
- **No scope dance.** `insufficient_scope` says the change needs approval where the plan is managed; the app does not start a step-up or open a portal from here.

## Platforms

iOS, Android, macOS, Windows and Linux, in the existing Usage page (`SettingsScaffold` + `GroupedListView`); nothing platform-specific, no entitlement, manifest or Xcode change. watchOS is untouched.

## Invariants this touches

- **Explicit profile.** Both RPCs carry the profile the page shows, never the server's active one (the Server care rule, as tools and memory do it). The profile switch from the page's subtitle menu reloads both the chart and the allowances.
- **API layering.** No new REST call and no change to `hermes_api`; the two gateway methods are in the pinned OpenRPC contract, and `test/gateway/gateway_contract_test.dart`'s `calledMethods` gains them so a release that drops one fails there.
- **Privacy.** Figures, plan name and setting are never logged, never in a breadcrumb and never in a span attribute. The two spans carry `hermes.*` server attributes plus an outcome (and `enabled` for the write).
- **App Lock.** The lock covers the whole app (`AppLockGate` takes it offstage), so the page draws nothing while locked; like the chart, the figures stay in the page's controller and go with it when the page is disposed.

## States to design

1. A window plan, three allowances, all with room (green), next to the chart.
2. One allowance nearly used (yellow) and one used up (red), including the large-model row exhausted with credits paying (`credits_pay: true`) and with credits not paying (`false`).
3. A paused plan (`payment_past_due` and any other reason).
4. A plan with no gauges: "No allowances reported".
5. A failed read: one row, Try again; light and dark.
6. The Keep going switch: off, on, asking for confirmation, turning on, and refused.
7. A gauge with no `left_fraction` and no `resets_at_ms`: "Not reported", "Reset time not reported"; a stale instant: "Reset time passed".
8. Largest text, German, phone and desktop width, Mac.
