# Spec Delta

## Purpose

Lets the owner of a Hermes usage-window plan see, in the app's Usage page, how much of each allowance is used and when it refills, and choose whether paid models keep going on credits past a full allowance.

## ADDED Requirements

### Requirement: Backend contract

Allowances SHALL come only from the gateway RPC methods `billing.state` and `billing.keep_going_on_credits`, both with the profile, verified at the pinned gateway contract (Hermes `a428f53`). The app SHALL read `plan_usage` (`kind`, `plan`, `gauges`, `paused_reason`, `credits_pay`), `keep_going_on_credits` and `error` from `billing.state`. `GET /api/analytics/usage` SHALL keep feeding the chart and SHALL NOT be expected to carry allowance figures.

#### Scenario: Every request

- **WHEN** the user opens the Usage page on a server with the billing methods
- **THEN** the app sends one `billing.state` with the page's profile, and sends `billing.keep_going_on_credits` only when the user confirms the switch

#### Scenario: A server without the methods

- **WHEN** `billing.state` answers the method-not-found error
- **THEN** the page shows no allowances and no error about them, and the chart is unchanged

#### Scenario: Shapes are read leniently

- **WHEN** a member of the answer is missing or of another type
- **THEN** that member reads as unknown, the rest of the answer is used, and nothing is reported as a problem because of it

### Requirement: One bar per allowance

For a plan whose `plan_usage.kind` is `usage_window`, the Usage page SHALL show one row per gauge in the server's order, each with its title, its used share and when it resets, the time in the locale's own unit forms. `day`, `week`, `month` and `top_tier` SHALL use the app's own words; any other id SHALL show the gauge's `title`, else its `label`. The bar SHALL fill with the used share (`1 - left_fraction`), coloured by the server's `style`.

#### Scenario: A window plan

- **WHEN** the account's plan reports allowances for today, this week and this month
- **THEN** three rows appear above the totals card, in that order, each with its percent used and its reset time

#### Scenario: A credits plan

- **WHEN** `plan_usage` is null or its `kind` is not `usage_window`
- **THEN** the page shows no allowance section

#### Scenario: An unknown allowance

- **WHEN** a gauge has the id `burst` with the title "Burst minutes"
- **THEN** its row is titled "Burst minutes"

### Requirement: Used share wording

The used share SHALL read `0% used` only when nothing is used, `<1% used` for a share that would round to zero, a whole percent otherwise, and `100% used` only when the allowance is exhausted. The percent SHALL be formatted for the locale.

#### Scenario: A sliver

- **WHEN** a gauge's `left_fraction` is 0.9995
- **THEN** its value reads "<1% used" and its bar shows a sliver

#### Scenario: Exhausted

- **WHEN** a gauge's `left_fraction` is 0
- **THEN** its value reads "100% used" and its caption starts "Used up"

### Requirement: Missing figures are never zero

A gauge without `left_fraction` SHALL show no bar and "Not reported" as its value. A gauge without `resets_at_ms` SHALL say that the reset time is not reported. Neither SHALL be shown as zero or as "resets soon". A reset instant at or before the clock SHALL say that the reset time passed.

#### Scenario: Partial gauge

- **WHEN** a gauge carries a label and a style but no `left_fraction` and no `resets_at_ms`
- **THEN** its row reads "Not reported" with the reset time not reported, and draws no bar

#### Scenario: A reset instant already behind the clock

- **WHEN** a gauge's `resets_at_ms` is earlier than now, as a stale payload can be
- **THEN** its row says the reset time passed, not that it resets soon

#### Scenario: A plan without gauges

- **WHEN** the plan reports `usage_window` with an empty gauge list
- **THEN** the section says that no allowances were reported

### Requirement: Paused plan and exhausted large models

When `plan_usage.paused_reason` is set, every allowance row SHALL say that included usage is paused, naming a failed payment when the reason is `payment_past_due`. An exhausted gauge whose scope is `top_tier` SHALL say whether large models stop until the reset or continue on credits, following `credits_pay`; when `credits_pay` is absent it SHALL say that Hermes did not say, never that they pause.

#### Scenario: Payment past due

- **WHEN** a window plan reports `paused_reason: payment_past_due`
- **THEN** each row's caption says the payment is past due and included usage is paused

#### Scenario: Large models used up

- **WHEN** the large-model allowance is exhausted and `credits_pay` is true
- **THEN** its row says large models continue on credits

#### Scenario: Large models used up, credits not reported

- **WHEN** the large-model allowance is exhausted and `credits_pay` is absent
- **THEN** its row says Hermes did not say whether they continue on credits

### Requirement: Keep going on credits

When `billing.state` reports `keep_going_on_credits` as a boolean, the page SHALL offer a "Keep going on credits" switch with that value. Turning it either way SHALL ask for confirmation first, then send exactly one `billing.keep_going_on_credits` with `{profile, enabled}` and move the switch only when the answer is `ok`. A null value SHALL hide the switch.

#### Scenario: Offered and turned on

- **WHEN** the setting is reported as off and the user turns it on and confirms
- **THEN** one call carries the profile and `enabled: true`, and the switch is on only after the server answers ok

#### Scenario: Cancelled

- **WHEN** the user turns the switch and cancels the confirmation
- **THEN** nothing is sent and the switch stays where it was

#### Scenario: Not offered

- **WHEN** `keep_going_on_credits` is null
- **THEN** no switch is drawn

#### Scenario: Refused

- **WHEN** the server answers `ok: false` with `error: insufficient_scope`
- **THEN** the switch stays where it was, the row says the change needs approval where the plan is managed, and nothing is sent again

#### Scenario: Offline

- **WHEN** the call fails or the socket closes before it is answered
- **THEN** the switch stays where it was, the row says the setting may have changed and how to check, never that it did not change, and nothing is resent

#### Scenario: A read that started before the change

- **WHEN** a read of the plan is still on its way while the user turns the switch and the server acknowledges it
- **THEN** the acknowledged position stays, and the older answer does not move the switch back

#### Scenario: A read older than a lost answer

- **WHEN** a read is still on its way while a change is lost
- **THEN** the older answer does not erase the line that says the setting may have changed

#### Scenario: An accepted change and what credits do

- **WHEN** the server acknowledges a change of the setting
- **THEN** the app reads the plan again, and until that answer lands an exhausted large-model allowance says Hermes did not say what happens, never a stale claim

#### Scenario: An account snapshot from before the change

- **WHEN** a read that departs after the acknowledgement answers the position from before it, as the cached account snapshot can
- **THEN** the switch keeps the acknowledged position, the large-model row still says Hermes did not say what credits do, and only a read the person asks for (Refresh, a pull, Try again) may correct both

### Requirement: Failure and retry

A failed `billing.state` SHALL leave the chart as it is and draw one row that says allowances could not be loaded, with a way to try again. An unauthorized answer SHALL draw nothing.

#### Scenario: Refused read beside a loaded chart

- **WHEN** the chart loaded and `billing.state` failed
- **THEN** the chart stays, and one row says allowances could not be loaded with Try again

#### Scenario: Unreachable server

- **WHEN** the chart itself has no report because the server is unreachable
- **THEN** the allowance failure is not drawn as well

#### Scenario: A refused read with its own words

- **WHEN** `billing.state` is refused and the server sends text of its own
- **THEN** the row shows that text; an answer with no text shows the generic detail

### Requirement: The page's profile

Both calls SHALL carry the profile the Usage page shows, and a profile change SHALL read the allowances again and drop an answer that belongs to the previous profile.

#### Scenario: Profile switch

- **WHEN** the user picks another profile in the page's menu
- **THEN** a `billing.state` with the new profile is sent, and an answer for the old one is ignored
