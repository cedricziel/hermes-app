# Proposal

## Why

Hermes 0.23 sells usage-window plans: instead of a credit balance, a plan carries several allowances (today, this week, this month, large models), each refilled on its own schedule. The gateway reports them on `billing.state` as `plan_usage.gauges`, and the CLI, the TUI and the desktop's Settings → Billing draw one bar per allowance with its reset time. The app's Usage page (Server care) shows only the local token and cost chart from `GET /api/analytics/usage`, which carries no allowance figures at all, so a subscriber cannot see how much of the plan is left anywhere in the app. The desktop also offers `billing.keep_going_on_credits`, the account setting that lets paid models continue on top-up credits when an allowance runs out; the app does not.

## What Changes

The Usage page gains an **Allowances** section above the totals card, drawn only when the server says the account is on a usage-window plan:

- one row per allowance, in the server's order: the app's word for a known id (`day`, `week`, `month`, `top_tier`), else the server's `title`, else the id; the share used ("62% used", "<1% used", "0% used"); a bar filled to the used share, coloured by the server's `style`; and when it resets ("Resets in 5h").
- a paused plan says so on every row; an exhausted large-model allowance says that large models stop or that they continue on credits, following the server's `credits_pay`.
- **Keep going on credits** as a switch, offered only when `billing.state` reports the setting (a non-null `keep_going_on_credits`), behind a confirmation; the switch moves only once the server confirms the change.

Every allowance read and the switch write use the profile the page shows, over the gateway RPC socket the app already holds.

## Non-goals

- No credits UI: the dollar plan/top-up bars of `usage.bars` and `billing.state.usage`, and the top-up balance, stay out. They are what the platform's `/usage` and `/topup` show for a credit account, and no screen in the app shows money against the account today.
- No subscription changes (`subscription.state`, `subscription.change`, `subscription.upgrade`), no top-up charge, no step-up flow: a change the server refuses for lack of the `billing:manage` scope is reported, not approved in the app.
- No change to the existing token and cost chart, its windows, its table or the `GET /api/analytics/usage` read.
- No polling: allowances are read when the page loads, when the page is refreshed and when the profile changes, like the chart.
- No notification, badge or server-care attention state for an exhausted allowance.

## Security and privacy impact

Allowance figures, plan names and the setting are billing data of the operator's account. They live in the page's controller only, are never written to preferences, secure storage, logs, breadcrumbs or spans, and are dropped when the page closes or the profile changes. App Lock takes the whole app offstage (as it does the chart), so nothing is drawn while locked; like the chart's figures, they stay in the page's controller until the page goes. Both RPCs carry the chat profile and nothing else about the person. No token or password is read or held. The response is parsed leniently and discarded on sign-out with the connection.

## Observability

- Span `server_care.allowances.fetch` with `hermes.*` server attributes and an `outcome` (`success`, `none`, `empty`, `unsupported`, `unauthorized`, `offline`, `refused`, `unreadable`, and `obsolete` for an answer dropped because the profile or the request was replaced): one round trip over the socket, worth timing and counting.
- Span `server_care.allowances.toggle` with `hermes.*`, `enabled` and `outcome` (the outcome's own name: `applied`, `refused`, `needsApproval`, `unsupported`, `offline`, `unreadable`, and `obsolete`): a write, worth seeing fail. It carries neither the plan name nor any figure.
- No breadcrumb: opening a page whose content is billing data adds nothing a crash report should carry. No event log: the span outcomes cover the counts.

## Design pass

Not reachable from this session: the Claude Design canvas and the Artifact tool are not available here, and a UI change needs a recorded pass. The brief is written to `docs/design-briefs/usage-allowances.md`, with the states, copy and decisions, so the owner can run the pass on the canvas; the canvas is the owner's step.
