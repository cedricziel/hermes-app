# Design brief: Usage allowances

Change: `openspec/changes/usage-allowances/`. Read its `design.md` for the server facts and the state machine; this brief is what the visual pass needs.

## Design (owner's step)

The Claude Design canvas is not reachable from this session (no Artifact tool), so this pass is the brief alone: the states, the copy and the decisions below. Running the canvas on the "Hermes App" design system and recording its artboards is the owner's step. Everything here is written so the canvas can be built from it and so the code matches it; where the canvas disagrees, bring both in line.

Decisions taken in writing this brief:

- The allowances are a section of the existing Usage page, not a page of their own: above the totals card, so "how much of my plan is left" is the first thing a subscriber reads, with the local token and cost chart below it as it is.
- The section header names the plan when the server sends one: "Allowances · Hermes Max". No plan name: "Allowances".
- One row per allowance, in the server's order, never sorted or merged.
- The bar fills with **used**, and the row's value repeats it in words: "62% used". Colour comes from the server's `style`; the value and the caption carry the meaning too, so colour is never alone.
- Absence is a sentence, not a zero: "Not reported" as the value with no bar, "Reset time not reported" as the caption.
- The switch lives under the allowance rows in the same section, and it asks before it changes: this setting spends top-up credits when an allowance runs out.
- A failed allowance read is one row with Try again, never a page-level state: the chart is the page's job.

## Who and why

Someone on a Hermes subscription that counts usage in allowances instead of credits. They open Server → Usage to answer "how much of today/this week is left, and what happens when it runs out?" Usually on a phone, sometimes at a Mac. They know what a plan is; they may not know that "credits" are the top-up balance behind the plan.

## Shared kit (reuse, do not invent)

- Page chrome stays `SettingsScaffold` with the existing Refresh action.
- The section is a `GroupedSection` inside the page's existing `GroupedListView`; rows use `GroupedMetrics.of(context)` sizes and theme colours (`context.hermesColors.success` / `.warning`, `colorScheme.error`), as `UsageModelList` does.
- The bar is the thin `LinearProgressIndicator` the model list already draws (`minHeight: 4`, `scheme.outlineVariant` track), not a new widget.
- The confirmation is `showConfirmDialog` (restrained Mac alert, Cupertino alert on iOS, Material dialog on Android); Cancel is the default and the confirm is not destructive.
- The failure row is a `GroupedActionRow` with a warning or error status and a compact "Try again" button; the empty state is a `GroupedRow`.

## Screen: Usage (allowance section)

Job: "Tell me how much of each allowance is left and when it comes back; let me choose what happens when one runs out."

Layout, top to bottom on the page:

1. Window and metric controls (unchanged).
2. **Allowances** section: plan name in the header; a footer line "Bars fill as you use each allowance." Row per allowance:
   - title: "Today", "This week", "This month", "Large models" for the four known ids, else the server's title, else the id;
   - value, right-aligned: "62% used";
   - caption under the title: "Resets in 5h" in the locale's own unit forms ("2d 3h", German "2 Tg. 3 Std."; "Resets soon" only under a minute; "Reset time not reported" when the server sent none; "Reset time passed" when the instant is already behind the clock, as a stale payload can be);
   - bar under the caption when the share is known: filled with used, in the server's tone;
   - exhausted: caption "Used up · Resets in 5h", value "100% used";
   - large-model row exhausted: "Large models continue on credits" when the server says credits pay, "Large models paused until it resets" when it says they do not, and "Large models: Hermes didn't say whether they continue on credits." when the server sends no `credits_pay` at all;
   - paused plan: every caption is the pause sentence instead, naming a failed payment when the server says so.
3. **Keep going on credits** switch row, only when the server reports the setting: title "Keep going on credits", subtitle "When an allowance runs out, paid models keep working on your credits."; while the change is on its way the switch is disabled and the caption says "Turning on…" / "Turning off…"; a refusal puts the switch back and adds an error line under it. A lost or unreadable answer is not a refusal: the switch stays put and the line says the setting may have changed and to refresh, because it is an account setting that spends credits.
4. Totals card, chart or table, models (unchanged).

## States

| State                       | What is drawn                                                  |
| --------------------------- | -------------------------------------------------------------- |
| Window plan, room left      | Rows with green bars, percent used, reset times                |
| Nearly used / used up       | Yellow and red bars, "100% used", "Used up · …"                |
| Large models used up        | As above, plus the credits sentence from `credits_pay`         |
| Paused                      | Row captions are the pause sentence; a failed payment is named |
| No gauges                   | "No allowances reported" with a short detail                   |
| Read failed                 | One row: "Allowances can't be loaded", the reason, Try again   |
| Unauthorized                | Nothing                                                        |
| Credits plan / older server | Nothing at all (no header)                                     |
| Switch offered, off / on    | The switch at its reported position                            |
| Switch turning on           | Switch disabled, caption "Turning on…"                         |
| Switch refused              | Switch back at its old position, error line, nothing resent    |
| Switch answer lost          | Switch stays put; "The setting may have changed; Refresh to check." Nothing resent |
| Partial gauge               | "Not reported", no bar, reset time not reported                |
| Stale reset instant         | "Reset time passed", never "Resets soon"                       |
| Large models, no `credits_pay` | "Large models: Hermes didn't say whether they continue on credits." |
| Change acknowledged, fresh read on its way | Switch at the new position; the large-model caption is the "didn't say" sentence until the read lands |
| Change acknowledged, read answers the old position | Switch keeps the acknowledged position and the caption stays "didn't say"; a Refresh may correct both |

## Copy

- Section header: "Allowances", or "Allowances · {plan}".
- Footer: "Bars fill as you use each allowance."
- Values: "{percent} used", "Not reported".
- Captions: "Resets in {duration}" (units: "{n}m", "{n}h", "{n}d", "{n}d {n}h"; German "Min.", "Std.", "Tg."), "Used up · Resets in {duration}", "Resets soon", "Reset time passed", "Reset time not reported", "Included usage is paused", "Included usage is paused: the plan's payment is past due", "Large models paused until it resets", "Large models continue on credits", "Large models: Hermes didn't say whether they continue on credits.".
- Empty: "No allowances reported" / "Hermes reported the plan without allowance figures. Refresh in a moment."
- Failure: "Allowances can't be loaded" with Hermes' own text when it sends one, else "Hermes didn't answer as expected.", and a "Try again" button.
- Switch: "Keep going on credits"; subtitle "When an allowance runs out, paid models keep working on your credits."; busy "Turning on…" / "Turning off…"; four error lines: "Couldn't change it. Try again in a moment." (a refusal, which did not happen), "Hermes didn't answer. The setting may have changed; Refresh to check." (a lost or unreadable answer), "Hermes needs billing approval for this change. Approve it where you manage your plan, then try again." (a scope refusal), and "This server can't change the setting." (the method is missing).
- Confirmation: title "Keep going on credits?"; turning on "When an allowance runs out, paid models keep working on your credits."; turning off "When an allowance runs out, paid models stop until it resets."; Cancel is the default; confirm "Turn on" / "Turn off".

Decision: no user-facing line says the switch may lag a server-side reversal. The row already says "The setting may have changed; Refresh to check." when an answer was lost, and a reversal made elsewhere is what the person's next Refresh is for; a permanent "may be out of date" hint on every row would train people to ignore it. The catalog's "Large models used up, credits not reported" board shows the exact card an acknowledged-but-stale read produces.

## Accessibility

- Each row is one semantic node: title, used percent, reset time, and the pause or used-up sentence when present. The bar is decorative (`ExcludeSemantics`) because the value already says the share.
- The switch keeps its own node and its title, as `GroupedSwitchRow` does.
- 44 pt touch targets, 28 pt on the Mac; text honours the largest size (rows wrap, the value moves under the title when it does not fit).
- Status is never colour alone: the words "used up", "paused" and the percent carry it.

## Differences by platform

None beyond the page's existing ones: Mac and iPad show the section inside the same page; the confirmation uses the platform's alert. Light and dark use the theme's colours.

## Corrections where this brief did not work

None yet; the canvas pass has not run.
