# Notifications Specification

## Purpose

Describes the local notifications the app posts when the agent has something for the user (a reply finished, a reply failed, or the agent is waiting for an approval or an answer), the policy that decides when one is shown, the user's on/off setting and the system permission flow, and how tapping a notification opens the matching chat. Notifications are local: they are posted by the running app when it sees the event on its own chat connection, or, for a turn sent from the watch, on the connection the phone opened for it. No push service is involved.

## Requirements

### Requirement: Notifiable events

The system SHALL post a local notification for exactly these chat events: a reply that completed, a reply that completed with failure, a reply that broke (the stream ended or failed while the reply was still pending, for example because the socket dropped or the gateway answered with an error, so that no completion arrived), an approval request from the agent, a clarifying question from the agent, a request from the agent for something the app cannot answer (a secret value or a sudo password), and a new message a Hermes profile delivered to the Pocketwing inbox (see the agent-messages spec). A broken reply SHALL be announced exactly like a failed one. A reply the user stopped SHALL NOT produce a notification. Streaming text, tool activity, title changes, thread binding and expiring input requests SHALL NOT produce a notification. The notification title SHALL be the chat's title, with the additions the agent-messages spec makes for a message from Hermes.

#### Scenario: Reply completes

- **WHEN** a reply finishes while a notification is warranted
- **THEN** a notification titled with the chat's title is shown

#### Scenario: Reply breaks while the user is away

- **WHEN** the app is in the background, the socket drops while a reply is pending and no completion arrived
- **THEN** a notification titled with the chat's title and the body "Reply failed" is shown

#### Scenario: Stream ends after the reply already completed

- **WHEN** the stream ends after the reply completed
- **THEN** no further notification is shown

#### Scenario: Streaming and tool events

- **WHEN** the agent streams text or runs a tool
- **THEN** no notification is shown

#### Scenario: Request the app cannot answer

- **WHEN** the agent asks for a secret value or a sudo password while a notification is warranted
- **THEN** a notification titled with the chat's title is shown

#### Scenario: Reply the user stopped

- **WHEN** the user stops a reply and it completes as stopped while the app is not in the foreground
- **THEN** no notification is shown

#### Scenario: Message from Hermes

- **WHEN** a Hermes profile delivers a message to the Pocketwing inbox while a notification is warranted
- **THEN** a notification titled with the new chat's title is shown

### Requirement: Notification body

For a completed reply the notification body SHALL be a one-line preview of the reply: whitespace runs collapsed to single spaces and trimmed, cut at 120 characters (counted as user-perceived characters, so an emoji is never split) with an ellipsis appended when cut. An empty reply SHALL use the body "Reply ready". A failed or broken reply SHALL use the body "Reply failed" and SHALL NOT include the error text. On iOS and macOS an approval request SHALL show the command it asks to run, or its description when the command is empty, and "Waiting for your approval" when both are empty; a question SHALL show the question, and a request with several questions SHALL show "Has a question for you". Request text SHALL be cut at 1000 characters with an ellipsis. Each approval and question notification SHALL carry a hidden-preview placeholder, "Waiting for your approval" or "Has a question for you", which the system shows in place of the body while previews are hidden (the Show Previews "When Unlocked" setting on a locked device, or "Never"). On Android the approval and question bodies SHALL stay "Waiting for your approval" and "Has a question for you", whatever choices the request offers. While App Lock is on, or before its saved setting has loaded, approval and question notifications SHALL use those generic bodies on every platform too, and SHALL carry no actions (see "Answering a request from its notification"). A request for a secret value, a sudo password or a vault prompt, and any request the app cannot answer, SHALL use "Waiting for you in Pocketwing" and SHALL NOT include anything about what is asked for.

#### Scenario: Long reply

- **WHEN** a reply of 200 characters completes
- **THEN** the body is its first 120 characters followed by an ellipsis

#### Scenario: Approval request

- **WHEN** the agent asks for approval to run `rm -rf build` on iOS or macOS
- **THEN** the body is "rm -rf build" and the placeholder is "Waiting for your approval"

#### Scenario: Locked device with previews hidden

- **WHEN** an approval notification arrives on a locked iPhone whose Show Previews setting is "When Unlocked"
- **THEN** the lock screen shows "Waiting for your approval" and not the command

#### Scenario: Question

- **WHEN** the agent asks "Which branch?" on iOS or macOS
- **THEN** the body is "Which branch?" and the placeholder is "Has a question for you"

#### Scenario: Android

- **WHEN** the agent asks for approval to run `rm -rf build` on Android
- **THEN** the body is "Waiting for your approval"

#### Scenario: App Lock on

- **WHEN** App Lock is on and the agent asks for approval to run `rm -rf build`
- **THEN** the body is "Waiting for your approval" and the notification has no actions

#### Scenario: Secret or sudo request

- **WHEN** the agent asks for a secret value named `SERVICE_API_KEY` or for a sudo password
- **THEN** the body is "Waiting for you in Pocketwing" and does not mention the variable or the kind of request

#### Scenario: Failed reply

- **WHEN** a reply completes with failure and an error text
- **THEN** the body is "Reply failed"

### Requirement: Attention policy

The system SHALL NOT post a notification while the app is in the foreground and the event belongs to the chat that is currently open. It SHALL post one when the app is not in the foreground, even for the open chat, and when the app is in the foreground but another chat (or no chat) is open. It SHALL post none while the user has notifications turned off, and none until the saved setting has finished loading. A chat counts as the open one only while the chat screen still shows the Hermes profile the turn was sent under; if the profile was switched since, the event belongs to a chat that is not open and SHALL be announced.

#### Scenario: Watching the chat

- **WHEN** the app is focused on chat A and a reply in chat A completes
- **THEN** no notification is shown

#### Scenario: Reply for another chat

- **WHEN** the app is focused on chat B and a reply in chat A completes
- **THEN** a notification for chat A is shown

#### Scenario: App in the background

- **WHEN** the app is not in the foreground and a reply completes in the open chat
- **THEN** a notification is shown

#### Scenario: Profile switched during a turn

- **WHEN** a reply is sent in chat A under profile P, the user then switches the chat screen to profile Q, which lists a chat with the same thread id, and the reply completes while the app is in the foreground
- **THEN** a notification for chat A of profile P is shown

#### Scenario: Notifications switched off

- **WHEN** the user has turned notifications off
- **THEN** no notification is shown for any event

### Requirement: Turns sent from the watch

The system SHALL post a notification for a turn sent from the watch and relayed through the phone, under the rules of "Notifiable events" and "Notification body": a reply that completed, a reply that completed with failure, a reply that broke (the connection dropped, the stream ended without a completion, or no event arrived for the send timeout) once the chat was known, and an approval request, a question or a request the watch cannot answer raised during the turn. An approval or a question SHALL be posted with the actions of "Answering a request from its notification", which watchOS shows on the watch. A broken reply SHALL be announced as a failed one. The system SHALL post it whichever chat the phone has open and whether or not the app is in front, because the phone's chat screen does not follow a turn it did not send, so "Attention policy" does not suppress it. Its title SHALL be the chat's title when the gateway named it during the turn, and "Hermes" otherwise. It SHALL replace an earlier notification for the same chat and profile. The system SHALL read the saved setting first when a watch request woke the app before it loaded, SHALL ask the operating system each time whether it may post (without prompting), SHALL NOT post while notifications are off or the system does not allow them, SHALL NOT post for a reply that broke before the chat was known, and SHALL NOT ask the operating system for permission on behalf of a watch turn.

#### Scenario: Reply completes while the wrist is down

- **WHEN** a turn sent from the watch completes with "Done. Two files changed." and notifications are on and permitted
- **THEN** a notification with the body "Done. Two files changed." is shown

#### Scenario: Chat named during the turn

- **WHEN** the gateway titles a new chat "Groceries" during a watch turn and the reply completes
- **THEN** the notification is titled "Groceries"

#### Scenario: Existing chat not renamed

- **WHEN** a watch turn into an existing chat completes without the gateway renaming it
- **THEN** the notification is titled "Hermes"

#### Scenario: Phone showing the same chat

- **WHEN** the phone app is in front on chat A and a turn the watch sent into chat A completes
- **THEN** a notification is shown

#### Scenario: Failed reply

- **WHEN** a watch turn completes with failure and an error text
- **THEN** the body is "Reply failed" and does not include the error text

#### Scenario: Turn breaks after the chat is known

- **WHEN** the connection drops after the chat was created or resumed and no completion arrived
- **THEN** a notification with the body "Reply failed" is shown

#### Scenario: Turn breaks before the chat is known

- **WHEN** the connection fails before the gateway reported a chat
- **THEN** no notification is shown

#### Scenario: Input request during a watch turn

- **WHEN** the agent asks for approval to run `rm -rf build` during a watch turn
- **THEN** an approval notification with its actions is shown

#### Scenario: Notifications off or not permitted

- **WHEN** notifications are off, or the user has never answered the permission prompt
- **THEN** no notification is shown and no permission prompt is raised

### Requirement: One notification per chat

The system SHALL identify a notification by its chat, and by the Hermes profile the chat belongs to when one is known, so that a newer notification for the same chat replaces the earlier one and chats of different profiles with the same thread id do not replace each other. The identifier SHALL be stable across app releases.

#### Scenario: Two replies in one chat

- **WHEN** two notifications are posted for the same chat
- **THEN** the second replaces the first in the notification centre

### Requirement: Supported platforms

The system SHALL post notifications on Android, iOS and macOS, on the Android channel "Agent activity". On other platforms it SHALL do nothing and report the permission as unavailable. A notification that cannot be shown SHALL be dropped without an error reaching the user.

#### Scenario: Unsupported platform

- **WHEN** the app runs on Windows or Linux and a reply completes
- **THEN** no notification is shown and no error is raised

### Requirement: Notification permission

The system SHALL ask the operating system for permission to post notifications, once, after the user's first send to the agent, provided the saved setting has loaded, notifications are on, and a permission answer has not already been recorded. Sends that only produce a canned local reply, without a real agent connection, SHALL NOT trigger the request. A granted or denied answer SHALL be recorded and remembered across launches, and a later grant clears an earlier denial. An answer of "unavailable" (unsupported platform, plugin failure, or no answer) SHALL NOT be recorded, so the question is asked again on a later send. A notification that becomes due while a permission request is in flight SHALL be shown only after the request resolves.

#### Scenario: First send

- **WHEN** the user sends their first message with notifications on and no permission recorded
- **THEN** the system permission prompt is requested exactly once, however many messages follow

#### Scenario: Permission denied

- **WHEN** the system answers that permission is denied
- **THEN** the denial is remembered and the app does not ask again

#### Scenario: Unavailable answer

- **WHEN** the permission request returns unavailable
- **THEN** nothing is recorded and the next send asks again

#### Scenario: Notifications off

- **WHEN** the user has turned notifications off
- **THEN** no permission request is made on send

### Requirement: Notification settings

The system SHALL let the user open a "Notifications" dialog from the account menu. The dialog SHALL contain a "Notify me" switch, on by default, which explains that alerts arrive when a reply finishes or Hermes needs the user while the app is not in front, that replies show a preview, and that approvals and questions show the command or the question and can be answered from the notification, hidden on a locked screen when the system hides previews there. When notifications are on and the system permission was denied, the dialog SHALL show "Turn on notifications for Pocketwing in system settings." The dialog SHALL also state that alerts arrive while Pocketwing is running, including for a short time after the user leaves it. The switch position and the permission outcome SHALL be persisted across launches. A change made while the saved values are still loading SHALL win over the loaded value.

#### Scenario: Default state

- **WHEN** the user opens the dialog on a fresh install
- **THEN** the switch is on and no permission hint is shown

#### Scenario: Turning off

- **WHEN** the user flips the switch off
- **THEN** notifications are disabled and the choice is kept for the next launch

#### Scenario: Permission was denied

- **WHEN** the system permission was denied and the switch is on
- **THEN** the dialog tells the user to enable notifications in system settings

#### Scenario: Denied but switched off

- **WHEN** the permission was denied and the switch is off
- **THEN** the permission hint is not shown

### Requirement: Tapping a notification opens its chat

The system SHALL open the chat a notification was posted for when the user taps it while the app is running. When the Chat and Kanban destinations are shown, the system SHALL select Chat on every tap, including a tap whose chat cannot be opened, so that the user is not left on the Kanban board, and SHALL dismiss the screens pushed over the board (a task, board management, the create form). When the tap started the app, the system SHALL select Chat and open that chat once the chat list has loaded. A tap that arrives while the chat list is still loading SHALL be held and applied when the list has loaded, and SHALL take precedence over the notification that launched the app. A notification carries the chat's thread id and, when known, its profile; a notification without a profile SHALL match on the thread id alone (so a notification posted by an earlier build, whose payload is a bare thread id, still works). A notification for a message from Hermes, and the summary of several, SHALL open as the agent-messages spec defines (switching profile and fetching the chat); for every other notification, if the target chat cannot be opened, because it belongs to a different profile than the one currently shown or is not in the loaded list, the selection SHALL NOT change (for a launch, the welcome view for a new chat is shown instead) and the system SHALL tell the user with the message "Could not open that chat." Opening a chat from a notification SHALL close the chat list drawer when it is open, and SHALL NOT close or pop any other screen the user has open, except the screens pushed over the Kanban board.

#### Scenario: Tap while running

- **WHEN** the user taps a notification for chat s2 while chat s1 is open
- **THEN** chat s2 opens

#### Scenario: Tap while Kanban is shown

- **WHEN** the user taps a notification for chat s2 while the Kanban destination is selected
- **THEN** the Chat destination is selected
- **AND** chat s2 is open

#### Scenario: Tap while a task is open over the board

- **WHEN** the user taps a notification while a task, board management or the create form is open over the Kanban board
- **THEN** that screen is dismissed and the Chat destination is selected

#### Scenario: Tap for an unknown chat

- **WHEN** a tapped notification other than a message from Hermes names a chat that is not in the list
- **THEN** the open chat stays as it was
- **AND** the message "Could not open that chat." is shown

#### Scenario: Tap made under another profile

- **WHEN** the profile of a notification other than a message from Hermes differs from the profile currently shown
- **THEN** the open chat stays as it was
- **AND** the message "Could not open that chat." is shown

#### Scenario: Tap while the list is loading

- **WHEN** the user taps a notification for chat s2 while the chat list is still loading
- **THEN** chat s2 is selected as soon as the list has loaded

#### Scenario: Tap while another screen is open

- **WHEN** the user taps a notification for chat s2 while a secondary screen such as Profiles or Bots is open over the chat
- **THEN** chat s2 is selected
- **AND** the secondary screen stays open

#### Scenario: Cold start from a notification

- **WHEN** the app was launched by tapping a notification for chat s2
- **THEN** chat s2 is selected once the list has loaded

### Requirement: Scheduled task runs

The system SHALL post a notification when a scheduled task has run since the app last saw it: one that succeeded ("Finished"), one that failed ("Failed"), and one that ran but whose delivery failed ("Result could not be delivered"). The title SHALL be the job's name, followed by its profile in brackets when it is not the sticky active profile. The body SHALL NOT include the job's prompt, its output or the server's error text. A job SHALL be judged to have run when its `last_run_at` is later than the one the app last saw for it; a job seen for the first time in this process SHALL set that baseline and post nothing, so that opening the app does not announce every past run. It SHALL replace an earlier notification for the same job. When more than five jobs have run since the last look, the system SHALL post one notification that says how many jobs ran and how many failed, in place of one each. The system SHALL NOT post for a muted job, while notifications are off, while the saved setting is loading, or while the scheduled task setting is off.

#### Scenario: Job succeeds

- **WHEN** the app is running and a job's `last_run_at` moves on with a last status of ok
- **THEN** a notification titled with the job's name and the body "Finished" is shown

#### Scenario: Job fails

- **WHEN** a job's last run failed with the error "Provider timeout"
- **THEN** the body is "Failed" and does not include the error text

#### Scenario: Delivery fails

- **WHEN** a job's last run succeeded and the server recorded a delivery error
- **THEN** the body is "Result could not be delivered"

#### Scenario: First look

- **WHEN** the app first loads jobs after starting
- **THEN** no notification is posted for runs that happened before

#### Scenario: Muted job

- **WHEN** a muted job runs
- **THEN** no notification is posted

#### Scenario: Many jobs at once

- **WHEN** seven jobs ran while the app was in the background and it returns to the foreground
- **THEN** one notification says that seven scheduled tasks ran and how many failed

#### Scenario: Job of another profile

- **WHEN** a job of profile `home` runs while `work` is the active profile
- **THEN** the title carries the name and "home"

### Requirement: Watching for runs

The system SHALL check the server's jobs for every profile with `GET /api/cron/jobs?profile=all` when the app comes to the foreground and every minute while it is in front, whatever destination is open, for as long as the cron routes answer, notifications are on and the scheduled task setting is on. While the app is in the background it SHALL NOT poll; on iOS and Android it SHALL make the same check, under the same conditions, during the background runs the system grants (see the background-refresh and background-refresh-alerts specs). The last run time seen for each job SHALL be kept on the device and shared by the foreground and background checks, so a run is announced at most once; the first check on a device, or after the scheduled task setting is turned on, SHALL only record the run times. When the Schedules destination is in front and the app is in front, a run SHALL update the list instead of posting a notification.

#### Scenario: On another destination

- **WHEN** the user is in the chat and a job runs
- **THEN** the next check posts its notification

#### Scenario: Schedules in front

- **WHEN** the Schedules destination is selected and a job runs
- **THEN** the row updates and no notification is posted

#### Scenario: Background

- **WHEN** the app is in the background and the system grants no background run
- **THEN** no jobs request is made

#### Scenario: Background run

- **WHEN** a job fails while the app is in the background and the system grants a background run
- **THEN** the run posts the job's "Failed" notification

#### Scenario: Announced once

- **WHEN** a background run announced a job's run and the user then opens the app
- **THEN** the check in front does not announce that run again

### Requirement: Mute a scheduled task

The system SHALL let the user mute and unmute a job from its detail. The mute SHALL be kept on the phone, keyed by profile and job id, and SHALL survive restarts. A job that no longer exists SHALL have its mute forgotten the next time the list loads.

#### Scenario: Mute survives restart

- **WHEN** the user mutes a job and restarts the app
- **THEN** the job is still muted

#### Scenario: Deleted job

- **WHEN** a muted job is deleted on the server and the list loads
- **THEN** its mute is dropped

### Requirement: Scheduled task setting

The system SHALL offer a switch for scheduled task results among the notification settings, on by default, that applies only while the general notification setting is on. Turning it off SHALL stop the watching for runs, and turning it on again SHALL start from a new baseline so that runs from the time it was off are not announced.

#### Scenario: Off

- **WHEN** the user turns the switch off
- **THEN** no jobs are checked for notifications and none are posted

#### Scenario: Back on

- **WHEN** the user turns it on again after jobs ran meanwhile
- **THEN** those runs are not announced

### Requirement: Tapping a scheduled task notification

The system SHALL open the Schedules destination on the job's detail when the user taps its notification, including one that started the app. A tap for a job that no longer exists SHALL show the list with a message that the job is gone. The notification SHALL carry the job's profile with its id, and a job of another profile SHALL open under that profile.

#### Scenario: Tap while the app runs

- **WHEN** the user taps the notification of a job
- **THEN** Schedules is in front with that job's detail

#### Scenario: Job gone

- **WHEN** the tapped job was deleted
- **THEN** the list is shown with a message that the job no longer exists

### Requirement: Answering a request from its notification

On iOS and macOS an approval or question notification SHALL carry actions that answer the request without opening the app. Every action SHALL require the device to be unlocked. Approval actions SHALL be "Allow once", "Allow for session", "Always allow" and "Deny", limited to and in the order of the choices the agent offered (`once`, `session`, `always`, `deny`); "Always allow" and "Deny" SHALL be marked destructive and SHALL NOT ask for confirmation. A question with one to four choices SHALL offer one action per choice, titled with the choice; a question with more than four SHALL offer the first three and "Other…", which opens the app on the chat. Every single question SHALL offer "Reply", a text input whose text is the answer. A multi-select question SHALL offer only "Reply" and "Open", and an open-ended question the same. A request with several questions and an approval that offers no choice the app knows SHALL carry no actions, only the placeholder. While App Lock is on, or before its saved setting has loaded, every approval and question SHALL carry no actions, only the placeholder, so that tapping the notification opens the app, which asks to be unlocked first. Turning App Lock on SHALL withdraw delivered notifications whose actions answer a request, and an action used while App Lock is on SHALL send nothing and post a notification for the chat with the body "Open Pocketwing to answer." A secret, sudo, vault or unsupported request SHALL carry no actions. Tapping the notification itself SHALL open the chat as before.

The category identifiers SHALL be `hermes.request.approval.<offered choices joined by ->`, `hermes.request.question`, `hermes.request.question.<hash of the action titles>`, and, with the placeholder alone, `hermes.request.approval` and `hermes.request.questions`; the action identifiers SHALL be `hermes.action.allow-once`, `hermes.action.allow-session`, `hermes.action.allow-always`, `hermes.action.deny`, `hermes.action.choice.0` to `hermes.action.choice.3`, `hermes.action.reply` and `hermes.action.open`, which "Other…" also uses.

An answer SHALL be sent with the gateway's `request.answer` RPC (`{id, result, profile}`, answered `{status: ok | expired}`; in the Hermes OpenRPC contract from `HERMES_REF` 167e9fd on): `{choice}` for an approval, `{answers: {<question id>: <answer>}}` for a question, where a multi-select reply is a JSON list holding the typed text. A request the server raised as an event frame (`approval.request`, `clarify.request`) rather than as a server-to-client request, which the notification records, and any request on a server that does not know `request.answer`, SHALL be answered the older way: an approval with `approval.respond` on the session resumed by its chat, a question with `clarify.respond`. A request `request.answer` reports `expired` SHALL NOT be resumed or answered another way. The app SHALL send it from the running app when it is running, including when iOS started a background launch for the action, and otherwise from that background launch, which signs in with the stored session. It SHALL be sent once, and the outcome SHALL be known within 25 seconds of the moment the system handed the action to the app, in time to post a follow-up; nothing SHALL be sent after that. When the answer cannot be sent in that time, its outcome never comes back, the server reports the request `expired`, or nobody is signed in, the system SHALL post a notification for the same chat with the body "Couldn't send your answer. Open Pocketwing to answer.", which opens the chat when tapped.

#### Scenario: Allow from the lock screen

- **WHEN** the user picks "Allow once" on an approval notification and unlocks with Face ID
- **THEN** the approval is answered `once` without the app coming to the front, and the turn continues

#### Scenario: Offered choices only

- **WHEN** the agent offers `once` and `deny` only
- **THEN** the notification offers "Allow once" and "Deny"

#### Scenario: Question with three choices

- **WHEN** the agent asks "Which branch?" with the choices `main`, `dev` and `release`
- **THEN** the notification offers "main", "dev", "release" and "Reply"

#### Scenario: Question with six choices

- **WHEN** the agent asks a question with six choices
- **THEN** the notification offers the first three choices, "Other…" and "Reply", and "Other…" opens the chat

#### Scenario: Typed reply

- **WHEN** the user picks "Reply" on a question notification and types "the second one"
- **THEN** the question is answered with "the second one"

#### Scenario: Request already gone

- **WHEN** the user answers from a notification after the request was answered in the app or expired
- **THEN** a notification "Couldn't send your answer. Open Pocketwing to answer." for that chat is shown

#### Scenario: Secret request

- **WHEN** the agent asks for a sudo password
- **THEN** the notification carries no actions

#### Scenario: App Lock turned on after the notification

- **WHEN** the user turns App Lock on while an approval notification with buttons is in the notification centre
- **THEN** that notification is withdrawn

#### Scenario: Button used while App Lock is on

- **WHEN** a button of a request notification is used while App Lock is on
- **THEN** no answer is sent and a notification for the chat says "Open Pocketwing to answer."

#### Scenario: App not running

- **WHEN** the user picks "Allow once" while Pocketwing is not running
- **THEN** iOS starts it in the background, it signs in with the stored session, and the approval is answered

#### Scenario: App Lock on

- **WHEN** App Lock is on and the agent asks a question
- **THEN** the notification says "Has a question for you" and carries no actions

### Requirement: Grouping per chat

On iOS and macOS the system SHALL group notifications by chat, identified by its profile and thread id together, and notifications of a scheduled task by its profile and job id, so that notifications of one chat stack together and those of different chats, or of chats with the same id in different profiles, do not.

#### Scenario: Two chats

- **WHEN** chat A and chat B each have a notification
- **THEN** the notification centre shows them in two separate groups

### Requirement: Time-sensitive requests

On iOS and macOS, notifications posted under a request category (`hermes.request.approval.<choices>`, `hermes.request.approval`, `hermes.request.question`, `hermes.request.question.<hash>` or `hermes.request.questions`), and notifications for a secret or sudo request and any other input the agent waits for SHALL use the time-sensitive interruption level, so that they are delivered during a Focus that allows time-sensitive notifications. Reply and scheduled-task notifications SHALL use the default level.

#### Scenario: Approval during a Focus

- **WHEN** a Focus that allows time-sensitive notifications is on and the agent asks for approval
- **THEN** the approval notification is delivered immediately

#### Scenario: Reply during a Focus

- **WHEN** the same Focus is on and a reply completes
- **THEN** the "Reply ready" notification is held like any other app's notification

### Requirement: Open-request badge

On iOS, on macOS (the Dock icon) and on Android launchers that support badges, the app icon SHALL show the number of requests waiting for the user (approvals, questions and other input) across all profiles, as known from the latest list of pending requests the app built. The badge SHALL be removed when the number is zero, when nobody is signed in, after sign-out, and while Pocketwing notifications are turned off. The badge SHALL be updated whenever the pending list changes, including when it is rebuilt in the background, and SHALL NOT be changed when the number is unchanged. On launchers or platforms without badge support nothing SHALL happen and no error SHALL reach the user.

#### Scenario: Two requests waiting

- **WHEN** one approval in profile `default` and one question in profile `work` are waiting
- **THEN** the app icon shows 2

#### Scenario: Request answered

- **WHEN** the user answers one of them in the app
- **THEN** the app icon shows 1

#### Scenario: Sign-out

- **WHEN** the user signs out
- **THEN** the badge is removed

#### Scenario: Notifications off

- **WHEN** the user turns Pocketwing notifications off while two requests wait
- **THEN** the badge is removed

### Requirement: Telemetry for notification presentation

The system SHALL record a `notification.badge` breadcrumb with `count` (`0`, `1`, `2-5` or `6+`) when the badge's bucket changes. It SHALL NOT record request text, chat titles, profile names or ids.

#### Scenario: Badge crumb

- **WHEN** the badge goes from 0 to 3
- **THEN** a `notification.badge` crumb with `count: 2-5` is added and nothing else about the requests

### Requirement: Scheduled-task alerts suspend without losing their baseline

While session activity is paused, the system SHALL stop scheduled-task polling and SHALL retain the last-run comparison baseline. It SHALL NOT start new checks, prune mutes, write a comparison baseline, or deliver a notification from work invalidated by that pause. A lookup or write already dispatched can still finish; suspension SHALL prevent its later client continuations from starting further work. Resuming authorized activity SHALL start a fresh check without waiting for invalidated lookups and SHALL announce a newly observed run once against the preserved baseline.

Before submitting a local notification after asynchronous platform initialization or category registration, the system SHALL recheck the caller's current session activity permission and SHALL drop a delivery whose permission was invalidated during preparation.

The backend contract SHALL remain `GET /api/cron/jobs?profile=all`, with job `id`, optional `profile`, `last_run_at`, and existing outcome fields parsed as before, and the existing active-profile lookup for alert titles. This change SHALL require no new backend route, response field, or minimum Hermes version beyond the existing cron routes.

#### Scenario: Job lookup completes after pause
- **WHEN** a job lookup completes after session activity pauses
- **THEN** its result changes neither the baseline nor mutes and posts no notification

#### Scenario: Fresh recovery outruns an invalidated lookup
- **WHEN** activity resumes while a lookup from before the pause remains pending
- **THEN** a fresh check starts and the old completion cannot replace the fresh check or publish its result

#### Scenario: Newly completed run after recovery
- **WHEN** an authorized resumed check sees a run newer than the preserved baseline
- **THEN** the run is announced once and subsequent checks of the same run are silent

#### Scenario: Local lookup or notification initialization completes after pause
- **WHEN** activity pauses while a baseline read, active-profile lookup, or guarded notification preparation is pending
- **THEN** completion cannot start a new state write or deliver that stale alert

#### Scenario: Paused polling and explicit checks
- **WHEN** polling time elapses or an explicit check is requested while paused or disposed
- **THEN** no new job lookup starts

### Requirement: Private chat announcements respect session suspension

While session activity is paused or disposed, the system SHALL NOT start a private chat announcement or a new device notification permission request. An announcement delayed by device permission or platform preparation SHALL NOT be delivered if session activity paused or was disposed during that delay. Resuming activity SHALL permit fresh announcements without reviving invalidated announcements.

A device permission result requested before suspension SHALL still be recorded. Notification taps and launch targets SHALL continue to be handed to the routing owner while session activity is paused.

This change SHALL preserve existing chat event and notification payload contracts. It SHALL add no backend route, RPC method, response field, or minimum Hermes version requirement.

#### Scenario: Session starts paused
- **WHEN** an announcement or device permission request is attempted while session activity is paused
- **THEN** no notification is posted and no permission prompt starts

#### Scenario: Permission result arrives after pause and resume
- **WHEN** an old announcement waits for permission and session activity pauses then resumes before the answer
- **THEN** the old announcement is discarded, the device answer is recorded, and a fresh authorized announcement may be delivered

#### Scenario: Native preparation crosses suspension
- **WHEN** session activity pauses or is disposed while notification preparation is pending
- **THEN** the final platform dispatch rejects the invalidated announcement even if session activity later resumes

#### Scenario: Notification navigation arrives during pause
- **WHEN** a notification tap or held launch target arrives while session activity is paused
- **THEN** the target reaches the routing owner without being silently discarded

#### Scenario: Earlier activity listener attempts notification work
- **WHEN** an earlier listener attempts an announcement or permission request while the activity signal already contains false
- **THEN** the notifier rejects the attempt even before its own activity listener runs

#### Scenario: Earlier activity listener resumes reentrantly
- **WHEN** an earlier listener resumes activity during the pause notification before the notifier observes the intermediate value
- **THEN** old delayed announcements are invalidated and fresh authorized announcements remain available

### Requirement: Messages from Hermes setting

The system SHALL offer a "Messages from Hermes" switch among the notification settings on Android, iOS and macOS, and not on Linux or Windows, on by default, that applies only while the general notification setting is on, and explains that it announces chats a Hermes profile starts for the user, that they arrive while the app is open (on Android and iOS, also when the system lets it check in the background), and that the text is hidden while App Lock is on. Turning it off SHALL stop the looks for messages from Hermes. Turning it on again, or turning the general notification setting on again while it is on, SHALL start from a new record so that messages delivered meanwhile are not announced. The switch position SHALL be persisted across launches.

#### Scenario: Default

- **WHEN** the user opens the Notifications dialog on a fresh install
- **THEN** "Messages from Hermes" is on

#### Scenario: Off

- **WHEN** the user turns the switch off and a profile delivers a message
- **THEN** no notification is posted for it

#### Scenario: Back on

- **WHEN** the user turns it on again after messages were delivered meanwhile
- **THEN** those messages are not announced

#### Scenario: Notifications off

- **WHEN** the general "Notify me" switch is off
- **THEN** the "Messages from Hermes" switch cannot be changed

#### Scenario: Notify me back on

- **WHEN** the user turns "Notify me" on again after messages were delivered while it was off
- **THEN** those messages are not announced
