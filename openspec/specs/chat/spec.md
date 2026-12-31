# Chat Specification

## Purpose

The chat screen is the app's main destination once the user is connected and signed in. It lists the conversations ("threads") the Hermes dashboard holds, shows their messages, sends new messages to the agent over the dashboard's `/api/ws` JSON-RPC socket, streams the reply, and lets the user answer the agent when it stops to ask for approval or clarification. This spec describes the behaviour of the code as it is today.

## Requirements

### Requirement: Thread list loading

The system SHALL load the first page of the thread list from the dashboard when the chat screen opens, showing a progress indicator while it loads, and SHALL list threads with the most recently active first. Archived sessions SHALL be left out of the list.

#### Scenario: Threads are listed

- **WHEN** the dashboard returns sessions for the chat screen
- **THEN** each session with a non-empty string id appears as a thread in the sidebar with its title and a relative time of its last activity (or its start time when it has no recorded activity)

#### Scenario: Session rows that do not fit are skipped

- **WHEN** a session row has no string id, or an id that is empty
- **THEN** that row is left out and the other rows are still listed

#### Scenario: Title fallbacks

- **WHEN** a session has no non-blank title
- **THEN** its preview text is used as the title, and when there is no preview either the title is "Untitled chat"

#### Scenario: A branch is marked

- **WHEN** a session row has a non-empty `_branched_from` and no `_reset_from`
- **THEN** its row in the thread list, on the phone, iPad, Material and Mac sidebars alike, shows a branch glyph before the title and "Branch" after the title in its accessibility label; a row with only `parent_session_id` (a compression continuation or a sub-agent run) shows none

#### Scenario: Loading fails

- **WHEN** the session list request fails
- **THEN** the screen shows "Could not load your chats" with a Retry button, and Retry loads the list again

#### Scenario: Active profile lookup fails

- **WHEN** the request for the active profile fails for any reason other than the server not having the route (404)
- **THEN** no session list is requested, the screen shows "Could not load your chats" with a Retry button, and no message can be sent until Retry has learned the profile, so nothing is listed or sent unscoped

#### Scenario: Account without sessions

- **WHEN** the dashboard returns no sessions
- **THEN** the chat shows the welcome view instead of a transcript

### Requirement: Thread list paging

The system SHALL request the thread list in pages of 50 and SHALL request the next page automatically when the end of the list scrolls into view. A "Show more" button SHALL be available at the end of the list for when the automatic request failed.

#### Scenario: Next page on scroll

- **WHEN** the user scrolls to the end of a list that has more sessions
- **THEN** the next page is requested once, at the offset following the previous page, and its threads are appended

#### Scenario: More pages are known from the total

- **WHEN** the dashboard reports a `total` in the list response
- **THEN** more pages are expected while the next offset is below that total

#### Scenario: More pages are guessed without a total

- **WHEN** the list response carries no `total`
- **THEN** more pages are expected while the page returned as many rows as were requested

#### Scenario: Pinned sessions repeat across pages

- **WHEN** a later page contains a thread that is already in the list (the dashboard appends pinned sessions to every page)
- **THEN** the duplicate is dropped and the list keeps one row per thread id

#### Scenario: Removal shifts the paging offset

- **WHEN** a thread is archived or deleted and the offset of the next page is above zero
- **THEN** the offset of the next page moves back by one, so the next page does not skip a session

#### Scenario: A page fails to load

- **WHEN** requesting a further page fails
- **THEN** the user is told "Could not load more chats" and the "Show more" button remains to retry

### Requirement: Thread ordering

The system SHALL order the sidebar with local drafts first, then pinned threads, then all others; within pinned and other server threads the most recently active SHALL come first.

#### Scenario: Pinned threads stay on top

- **WHEN** the dashboard lists pinned and unpinned sessions
- **THEN** the pinned threads appear above the unpinned ones, each with a pin marker

#### Scenario: A draft stays above server threads

- **WHEN** the user starts a new chat that the dashboard does not yet hold
- **THEN** it appears at the top of the list, above pinned threads

### Requirement: Thread search

The sidebar SHALL offer a search field above the thread list. While it holds text, the system SHALL search the active profile's sessions on the dashboard once the user has stopped typing for a short pause, and SHALL show the results in place of the thread list. Each result SHALL show the chat's title and the text that matched, with the matched words emphasised. Tapping a result SHALL open that chat, including one the loaded pages of the thread list do not hold. Clearing the field SHALL show the thread list again, and switching profile SHALL clear the search.

The system SHALL rely on `GET /api/sessions/search?q=<text>&limit=<n>&profile=<name>`, which answers `{"results": [...]}`. Each row carries `session_id` (and usually `id`), and may carry `title`, `preview`, `snippet` (FTS5 text with matches wrapped in `>>>` and `<<<`), `last_active` and `session_started` (epoch seconds). Rows without a usable id SHALL be skipped. The route exists in the Hermes version the real-backend contract test is pinned to.

#### Scenario: Results replace the list

- **WHEN** the user types a query and pauses
- **THEN** the dashboard is searched once for it on the active profile and the matching chats are shown instead of the thread list, each with its title and matched text

#### Scenario: A branch among the results is marked

- **WHEN** a result is a chat of the sidebar's profile that the loaded thread list holds as a branch
- **THEN** its result row shows the same glyph and label; the search route does not say which chat is a branch, so a result of a chat that is not loaded, or of another profile, shows none

#### Scenario: Typing does not search on every key

- **WHEN** the user types several characters in quick succession
- **THEN** only the text present after the pause is searched

#### Scenario: No match

- **WHEN** the search returns no rows
- **THEN** the sidebar says that no chat matches the query

#### Scenario: Search fails

- **WHEN** the search request fails
- **THEN** the sidebar says the search failed, and the thread list is unchanged

#### Scenario: Opening a result not in the loaded list

- **WHEN** the user taps a result for a chat older than the loaded pages
- **THEN** that chat is fetched, added to the list and opened

#### Scenario: Clearing the search

- **WHEN** the user clears the field
- **THEN** the thread list is shown again

### Requirement: Opening a thread and loading messages

The system SHALL select a thread when the user taps it and SHALL load that thread's messages from the dashboard the first time it is opened, not before. When the list has loaded, no thread SHALL be selected and the welcome view for a new chat SHALL be shown, unless a notification that launched the app names a thread, which SHALL be opened.

#### Scenario: Welcome view on load

- **WHEN** the thread list has loaded
- **THEN** no thread is selected, the welcome view is shown, and no thread's messages are fetched

#### Scenario: Another thread is opened

- **WHEN** the user opens a thread whose messages were not loaded yet
- **THEN** its messages are fetched and shown

#### Scenario: Reopening does not refetch

- **WHEN** the user opens a thread whose messages were already loaded, or that was created in this session
- **THEN** its messages are shown from memory without another request
- **AND** this holds after a send that gave up too: the read it asked for happens when the send fails, not when the thread is opened

#### Scenario: Loading messages fails

- **WHEN** fetching the messages of a thread fails
- **THEN** the user is told "Could not load this chat", and opening the thread again tries the fetch again

#### Scenario: Only user and assistant turns are shown

- **WHEN** a session's messages contain rows with a role other than `user` or `assistant` (system rows, tool result rows)
- **THEN** those rows are not shown

#### Scenario: Assistant turns keep their tool calls

- **WHEN** an assistant row carries OpenAI-style `tool_calls`
- **THEN** each call with a function name appears as a completed tool call card on that message, with the call's arguments string as its summary, and a null content is treated as empty text

#### Scenario: Tool results are put on their calls

- **WHEN** a `tool` row carries a `tool_call_id` and string content
- **THEN** that content is the result of the call with that id, shown on its card, and the row itself is not shown

#### Scenario: A long thread opens on its newest rows

- **WHEN** a thread's messages are fetched
- **THEN** the newest rows are requested (`order=latest`, a `limit` of 100, `offset` 0), not the whole session

#### Scenario: Scrolling to the top reads older rows

- **WHEN** the user scrolls to the top of a thread whose last page came back full
- **THEN** the next older page is fetched and put above the messages already shown, without moving what the user is looking at
- **AND** the page rereads the newest rows just after it, so a call at the page edge still gets its result, and a message already held is not added twice
- **AND** once a page comes back short, scrolling to the top asks for nothing more

#### Scenario: Loading older rows fails

- **WHEN** fetching an older page fails
- **THEN** the user is told "Could not load earlier messages", and scrolling to the top again tries again

#### Scenario: Timestamps

- **WHEN** message or session rows carry timestamps
- **THEN** they are read as epoch seconds, and a missing timestamp is read as the epoch

### Requirement: Rendering of messages

The system SHALL render a message as its tool call cards, each after the reasoning that led to it, with each agent input request card right after the tool call that was running when it arrived, then the reasoning that followed the last call, then the text, then a thinking indicator, and SHALL render message text as markdown.

#### Scenario: What follows an input request renders below it

- **WHEN** a reply reasons, writes text or starts tool calls after an input request arrived
- **THEN** those render below the request's card, and the request's card stays below the tool call that asked it

#### Scenario: Thinking indicator

- **WHEN** an assistant reply is pending with no text yet, no reasoning yet and no input request is waiting
- **THEN** a thinking indicator (three pulsing dots) is shown in place of text

#### Scenario: No indicator while the agent waits for the user

- **WHEN** a reply is still thinking and one of its input requests is pending
- **THEN** the thinking indicator is hidden

#### Scenario: No indicator once reasoning shows

- **WHEN** a reply is still thinking and has reasoning
- **THEN** the thinking indicator is hidden and the reasoning block is shown

#### Scenario: Failed reply

- **WHEN** a reply ended in error and has text
- **THEN** its text is drawn in the error colour

#### Scenario: Empty thread

- **WHEN** the open thread has no messages, or no thread is selected
- **THEN** the welcome view shows "Where should we begin?" (with the user's display name appended when known) and four starter prompts as defined by "Context-based starter prompts"

#### Scenario: Responsive layout

- **WHEN** the available width is at least 900 logical pixels
- **THEN** the thread rail is permanently shown beside the transcript, with the thread title above it
- **AND WHEN** the width is smaller
- **THEN** the rail opens as a drawer and the thread title is shown in the app bar

### Requirement: Context-based starter prompts

The system SHALL show four starter prompts in the welcome view. It SHALL build them on the device from the active profile's context, without calling a model, taking at most one prompt from each of these sources in this order:

1. Scheduled jobs: a job whose last run failed. The prompt reads "Why did the scheduled job '<name>' fail on its last run?".
2. Kanban, only while the dashboard reports the Kanban plugin as enabled: a task in the default board with status `blocked`, or else one with status `review`. The prompt reads "What's blocking the Kanban task '<title>'?" or "What's left before the Kanban task '<title>' is done?".
3. Recent chats: the most recently active chat of the profile that has a title and is not the chat on screen. The prompt reads "Pick up '<title>'".
4. Skills: the enabled skill with the highest use count, if its use count is above zero. The card reads "Use the <name> skill to…" and puts "Use the <name> skill to " into the composer for the user to finish.

When several items of a source qualify, the system SHALL pick the most recent one (by last run time for jobs, by the board's order for tasks). The system SHALL fill the remaining slots with generic prompts that make sense on any server, in a fixed order. Each prompt SHALL show an icon for its source.

The system SHALL show the generic prompts immediately and SHALL replace them with the contextual prompts once, when every source has answered, failed or timed out. A source that fails, times out, or answers with rows it cannot parse SHALL be left out without showing an error. The context SHALL be loaded again when the active profile changes, and when the welcome view is shown again, by a change in the chat or by the app coming back to the front, and the last load is more than five minutes old.

Tapping a generic prompt SHALL send it as a message. Tapping a job, Kanban or skill prompt SHALL put its text into the composer without sending it, replacing any text already there. Tapping a recent-chat prompt SHALL open that chat.

The system SHALL rely on these dashboard routes, which the Schedules, Kanban and Skills screens already use: `GET /api/cron/jobs?profile=<name>` (a job's `name`, `last_run_at`, `last_status`, `state`), `GET /api/dashboard/plugins` (an entry with `name: kanban`), `GET /api/plugins/kanban/board` (tasks with `title` and `status`) and `GET /api/skills?profile=<name>` (`name`, `enabled`, `usage`). It needs no newer Hermes version than those screens.

#### Scenario: New install with no context

- **WHEN** the welcome view is shown and no source yields a prompt
- **THEN** four generic prompts are shown, and tapping one sends it as a message

#### Scenario: Every source yields a prompt

- **WHEN** a scheduled job's last run failed, the Kanban plugin is on and a task is blocked, the profile has an earlier titled chat, and an enabled skill has been used
- **THEN** the welcome view shows, in this order, the failed-job prompt, the blocked-task prompt, the recent-chat prompt and the skill prompt, each with its source icon, and no generic prompt

#### Scenario: Some sources yield a prompt

- **WHEN** only the recent-chat source yields a prompt
- **THEN** the recent-chat prompt is shown first, followed by three generic prompts

#### Scenario: Kanban plugin off

- **WHEN** the dashboard does not report the Kanban plugin as enabled
- **THEN** no Kanban prompt is shown and the Kanban board is not requested

#### Scenario: Review task when nothing is blocked

- **WHEN** the Kanban plugin is on, no task is blocked and a task is waiting for review
- **THEN** the Kanban prompt asks what is left before that task is done

#### Scenario: Source fails

- **WHEN** listing the scheduled jobs fails or times out
- **THEN** no job prompt is shown, the other sources still yield their prompts, and no error is shown

#### Scenario: Prompts swap once

- **WHEN** the welcome view is shown before the context has loaded
- **THEN** the generic prompts are shown, and they are replaced by the contextual prompts once, after every source has answered, failed or timed out

#### Scenario: Tapping a specific prompt fills the composer

- **WHEN** the user taps the failed-job, Kanban or skill prompt
- **THEN** its text is put into the composer, replacing what was there, and nothing is sent

#### Scenario: Tapping a recent-chat prompt opens the chat

- **WHEN** the user taps "Pick up '<title>'"
- **THEN** that chat is opened and nothing is sent

#### Scenario: Profile switch

- **WHEN** the user switches to another profile while the welcome view is shown
- **THEN** the prompts are rebuilt from the new profile's jobs, chats and skills

### Requirement: Starting and continuing threads

The system SHALL let the user start a local draft thread with "New chat" and SHALL bind it to the dashboard when the first message is sent. Sending to a thread the dashboard already holds SHALL continue that thread's session.

#### Scenario: New chat

- **WHEN** the user taps "New chat"
- **THEN** a draft thread titled "New chat" appears at the top of the list and is selected, and no request is made

#### Scenario: Sending without any thread selected

- **WHEN** the user sends a message while no thread is selected
- **THEN** a thread is created locally, titled after the message, and selected

#### Scenario: Draft is bound to the dashboard

- **WHEN** the transport reports the id the dashboard stored a new thread under
- **THEN** the draft takes that id, keeps its transcript, stays a single row in the list, and its next message continues that session

#### Scenario: Server thread continues

- **WHEN** the user sends a message in a thread the dashboard holds
- **THEN** the message is sent under that thread's id, and it appears after the messages already loaded

### Requirement: Streaming the reply

The system SHALL stream the assistant reply into the transcript as it arrives and SHALL keep streaming into the reply's own thread when the user switches to another thread.

#### Scenario: Deltas stream in

- **WHEN** reply text chunks arrive
- **THEN** they are appended to the reply, which moves from thinking to streaming

#### Scenario: Completion

- **WHEN** the reply completes with a final text
- **THEN** the reply shows that text in full, replacing what had streamed since the last text sealed before a tool call or by an interim message, and is finished
- **AND WHEN** the final text is empty
- **THEN** the text that had streamed is kept

#### Scenario: Final already shown as an interim message

- **WHEN** the completion is marked `response_previewed` or `response_reused`
- **AND WHEN** its text equals the text last sealed by an interim message, or the text that streamed since
- **THEN** the reply is finished without showing that text a second time
- **AND WHEN** its text appears nowhere in the reply
- **THEN** it is shown as for any other completion

#### Scenario: Final rewritten after streaming

- **WHEN** the completion is marked `response_transformed`
- **THEN** its text replaces what had streamed since the last seal, even when it shares no prefix with it

#### Scenario: Interim message for text that already streamed

- **WHEN** an interim message arrives with `already_streamed` true
- **THEN** the text that streamed since the last seal is sealed in the interim message's form, and nothing is added twice
- **AND WHEN** an interim message arrives with `already_streamed` false
- **THEN** any text that had streamed since the last seal is sealed as it is, and the interim message's text is sealed after it

#### Scenario: Thinking text is not reply text

- **WHEN** a `thinking.delta` event arrives
- **THEN** nothing is added to the reply text or its reasoning (an explained provider wait may update the status line, see "Reply status line")

#### Scenario: Reply completes while the user looks elsewhere

- **WHEN** the user switches to another thread before the reply finishes
- **THEN** the reply lands in its own thread, and opening that thread shows the reply so far

#### Scenario: Thread title from the dashboard

- **WHEN** the dashboard names or renames the thread while the reply streams
- **THEN** the new title replaces the thread's title in the sidebar and in the top bar

### Requirement: Local thread titling

The system SHALL title a thread that has no messages after its first message, cut to 48 characters followed by an ellipsis when longer, until the dashboard supplies a title.

#### Scenario: Long first message

- **WHEN** the first message of a thread is longer than 48 characters
- **THEN** the thread is titled with its first 48 characters followed by an ellipsis

#### Scenario: Short first message

- **WHEN** the first message is 48 characters or shorter
- **THEN** the thread is titled with the message

### Requirement: Tool call cards

The system SHALL show each tool the agent runs as a card in the reply with the tool name, a summary, and a status of running, completed or failed. A `memory` call whose result says the memory is full (see the memory-tool-calls spec) SHALL show a warning status instead of failed, since nothing went wrong and the agent usually retries.

#### Scenario: Tool runs and completes

- **WHEN** a tool starts
- **THEN** a running card with the tool's name and context summary appears
- **AND WHEN** that tool finishes
- **THEN** the card shows completed

#### Scenario: Tool fails

- **WHEN** a tool finishes and its result carries a non-empty `error`
- **THEN** its card shows failed

#### Scenario: Memory is full

- **WHEN** the `memory` tool finishes with `success: false`, an `error` starting "Memory at " and a `usage` of the form "X/Y"
- **THEN** its card shows a warning status, not failed

#### Scenario: Matching by name

- **WHEN** a tool finishes
- **THEN** the first still-running card with that name is settled and other cards are untouched
- **AND WHEN** no running card has that name
- **THEN** nothing changes

#### Scenario: Tools that never report back

- **WHEN** the reply completes, or the stream breaks, while a tool is still running
- **THEN** that card is settled, as completed after a successful reply and as failed after a failed reply or a broken stream

### Requirement: Reply error handling

The system SHALL end a reply that failed or whose stream broke as an error, and SHALL let the user send again.

#### Scenario: Failed completion

- **WHEN** the gateway completes a turn with status `error`
- **THEN** the reply is marked as an error and shows the message text the gateway supplied

#### Scenario: Failed completion with a partial answer

- **WHEN** the gateway completes a turn with status `error` and `partial` true
- **THEN** the completion's text is kept as the reply's answer, and the reply is marked as an error showing the completion's `error` as the explanation

#### Scenario: Failed completion without text

- **WHEN** the gateway completes a turn with status `error` and supplies no message text
- **THEN** the reply is marked as an error, keeps any text that had already streamed, and otherwise shows "Something went wrong. Try sending it again."

#### Scenario: Error event without a completion

- **WHEN** an `error` event arrives for the reply's runtime session while the turn runs, and no completion follows before the session settles
- **THEN** the reply is marked as an error showing the event's `message`, and keeps any text that had already streamed
- **AND WHEN** a failed completion arrives after the `error` event
- **THEN** the reply shows one error, not two

#### Scenario: Stream drops or ends without completion

- **WHEN** the socket drops and the reply cannot be picked up again (see "Reconnecting a live reply"), the gateway answers a request with an error, or the stream ends before a completion
- **THEN** the reply is marked as an error, keeps any text that had already streamed, and otherwise shows "Something went wrong. Try sending it again."
- **AND** the user is notified that the reply failed when a notification is warranted, as for a failed completion (see the notifications spec)

#### Scenario: The selected profile no longer exists

- **WHEN** the gateway answers `session.create` or `session.resume` with the JSON-RPC error 4064 because the profile the chat is showing was deleted or never existed
- **THEN** the reply is marked as an error and shows "That profile is no longer available. Pick another one." instead of the generic message
- **AND** the request is not retried, the user's message stays in the thread, and the text the gateway put in the error is never shown
- **AND** the user is notified that the reply failed when a notification is warranted, as for any other failed reply

#### Scenario: Sending again after a failure

- **WHEN** a reply failed
- **THEN** the user can send another message in the thread

#### Scenario: A late completion proves the failed reply finished

- **WHEN** a reply was settled as an error and a completion that did not fail arrives for its turn afterwards
- **THEN** its error note goes, the completion is applied as for any finished reply, and the reply reads as finished

### Requirement: Gateway session handling

The system SHALL send a message by starting a new gateway session (`session.create`) when the thread is not yet known to the dashboard, or resuming the thread's stored session (`session.resume` with its id) otherwise, then submitting the text to the resulting runtime session with `prompt.submit`; the reply SHALL arrive as events of that runtime session. Right after opening a connection and before any session call, the system SHALL tell the gateway that it answers server-to-client requests (`client.capabilities` with `server_requests: true`); a gateway that does not know the method answers with an error, which the system SHALL ignore. When the chat is showing a Hermes profile, the system SHALL pass that profile's name as the `profile` param of `session.create` and `session.resume`, so the session is created in and resumed from that profile rather than the dashboard's own.

#### Scenario: New thread

- **WHEN** a message is sent without a thread id
- **THEN** `session.create` is requested, the stored session id it returns is reported as the thread's id, and `prompt.submit` is requested with the runtime session id and the text

#### Scenario: Existing thread

- **WHEN** a message is sent with a thread id
- **THEN** `session.resume` is requested with `session_id` set to that id and `prompt.submit` is requested on the runtime session id it returns

#### Scenario: Events that arrive before the resume answer

- **WHEN** the gateway pushes events of the resumed runtime session before it answers `session.resume`
- **THEN** those events are kept and delivered in order once the runtime session is known, not dropped

#### Scenario: New thread in a profile

- **WHEN** a message is sent without a thread id while the chat shows the profile "work"
- **THEN** `session.create` is requested with `profile` set to "work"

#### Scenario: Existing thread in a profile

- **WHEN** a message is sent with a thread id while the chat shows the profile "work"
- **THEN** `session.resume` is requested with `session_id` set to that id and `profile` set to "work"

#### Scenario: Profile changes between sends

- **WHEN** the user switches the chat to another profile and sends a message
- **THEN** the session is created or resumed under the newly shown profile, not the previous one

#### Scenario: No profile known

- **WHEN** the server has no active-profile route (404), so it reports none
- **THEN** `session.create` and `session.resume` are requested without a `profile` param, and the dashboard uses its own profile

#### Scenario: Events of other sessions

- **WHEN** an event arrives for another runtime session, or of a type the app does not model
- **THEN** it is ignored

#### Scenario: Prompt is rejected

- **WHEN** `prompt.submit` is answered with a JSON-RPC error
- **THEN** the send fails instead of hanging, and the reply is marked as an error

#### Scenario: Connection is opened lazily and reused

- **WHEN** no message has been sent yet
- **THEN** no socket is opened
- **AND WHEN** several messages are sent
- **THEN** one connection is reused, and a new one is opened when the previous one has closed or when an earlier connection attempt failed

#### Scenario: Credentials for the socket

- **WHEN** the dashboard requires sign-in
- **THEN** each connection first requests a fresh single-use ticket and joins with it as the `ticket` query parameter
- **AND WHEN** the dashboard does not require sign-in
- **THEN** the connection joins with the session token embedded in the dashboard's start page as the `token` query parameter, and fails if the page carries none

#### Scenario: Socket URL

- **WHEN** the socket URL is derived from the server address
- **THEN** it uses `ws` for `http` and `wss` for `https`, keeps any path prefix the dashboard is served under, and appends `/api/ws`

#### Scenario: Capability is announced once per connection

- **WHEN** a connection is opened
- **THEN** `client.capabilities` is requested with `server_requests` set to true before `session.create` or `session.resume`, and not again on that connection

#### Scenario: Gateway does not know the capability call

- **WHEN** `client.capabilities` is answered with a JSON-RPC error
- **THEN** the connection is used as usual and the send does not fail

#### Scenario: Requests of other sessions

- **WHEN** a server-to-client request arrives for another runtime session
- **THEN** it is not shown in this reply and it is not answered by it

### Requirement: Thread actions

The system SHALL offer rename, pin or unpin, archive, and delete on threads the dashboard holds, from a menu on each row, a long press and a secondary click. Local drafts and mock threads SHALL have no actions until the dashboard stores them. Only one action per thread SHALL run at a time, and every action SHALL be sent for the profile the thread was listed under.

#### Scenario: Rename

- **WHEN** the user chooses Rename
- **THEN** a dialog offers the current title to edit, and Save sends the trimmed new title
- **AND** the new title is shown at once and then replaced by the title the dashboard stored

#### Scenario: Rename not saved

- **WHEN** the user cancels, leaves the title empty, or leaves it unchanged
- **THEN** no request is sent

#### Scenario: Rename fails

- **WHEN** the dashboard refuses the rename
- **THEN** the old title comes back and the user is told "Could not rename this chat", followed by the dashboard's explanation when it answered with status 400 and a `detail` text

#### Scenario: Pin

- **WHEN** the user pins a thread
- **THEN** it moves into the pinned group at the top of the list at once and the pinned flag is sent; the menu then offers "Unpin"
- **AND WHEN** the dashboard refuses
- **THEN** the thread moves back and the user is told "Could not pin this chat" or "Could not unpin this chat"

#### Scenario: Archive

- **WHEN** the user archives a thread
- **THEN** the archived flag is sent, and the thread is removed from the list only after the dashboard accepted it
- **AND WHEN** the dashboard refuses
- **THEN** the thread stays and the user is told "Could not archive this chat"

#### Scenario: Delete needs confirmation

- **WHEN** the user chooses Delete
- **THEN** a dialog "Delete this chat?" asks for confirmation, and cancelling deletes nothing
- **AND WHEN** the user confirms
- **THEN** the session is deleted and the thread is removed from the list only after the dashboard accepted it; a refusal keeps the thread and reports "Could not delete this chat"

#### Scenario: The open thread is removed

- **WHEN** the open thread is archived or deleted
- **THEN** the first remaining thread is opened and its messages loaded
- **AND WHEN** none remain
- **THEN** the welcome view is shown

### Requirement: Approval requests

The system SHALL show an approval request the agent raises during a turn as a card in the reply, with the request's description, its command in a monospace block, and one button per choice the agent allows (Allow once, Allow for session, Always allow, Deny). When the request names no choices, the card SHALL offer Allow once and Deny only.

#### Scenario: Approval card appears

- **WHEN** an approval request arrives
- **THEN** a card titled "Approval needed" is added to the reply, only the offered choices are shown as buttons, and the thinking indicator is hidden

#### Scenario: Request without choices

- **WHEN** an approval request arrives with an empty or missing choice list
- **THEN** the card shows "Allow once" and "Deny" as buttons, and no others

#### Scenario: Answering

- **WHEN** the user taps a choice
- **THEN** the choice is sent for that request, the buttons are disabled while it is in flight, and once accepted the card shows the outcome ("Allowed once", "Allowed for this session", "Always allowed" or "Denied") with no buttons

#### Scenario: Always allow is confirmed

- **WHEN** the user taps "Always allow"
- **THEN** a dialog "Always allow this?" asks first, and cancelling sends nothing and leaves the card usable

#### Scenario: Answer fails

- **WHEN** sending the answer throws
- **THEN** the card stays open with "Could not send your answer. Try again." and the user can retry

#### Scenario: Request no longer pending

- **WHEN** the gateway reports that nothing was waiting on the request, or the request is no longer known to the app
- **THEN** the card is locked as expired with "This request timed out"

#### Scenario: Expiry

- **WHEN** an expire event names the request
- **THEN** only that pending card is locked as expired
- **AND WHEN** the reply completes or its stream breaks
- **THEN** every card still pending is locked as expired

#### Scenario: Expiry during an in-flight answer

- **WHEN** the request expires while an answer is being sent
- **THEN** the late acceptance does not overwrite the expired state

#### Scenario: No handler

- **WHEN** the screen has no transport to answer through
- **THEN** the buttons are disabled

### Requirement: Clarify requests

The system SHALL show a clarify request as a card "Hermes has a question" with one question, or a batch of questions, each answered by choosing from choices (one, or several when multi-select) or by typing when it has no choices.

#### Scenario: Single question

- **WHEN** a single question with choices is raised
- **THEN** it shows its choices, "Send" is disabled until one is picked, picking another choice replaces the first, and the answer is sent without a question id

#### Scenario: Open-ended question

- **WHEN** a question has no choices
- **THEN** a text field is shown, the trimmed text is sent as the answer, and Send stays disabled while it is empty

#### Scenario: Multi-select

- **WHEN** a question allows several choices
- **THEN** tapping a picked choice again drops it, and the answer is sent as a JSON array in a string

#### Scenario: Batch

- **WHEN** a batch of questions is raised
- **THEN** answers stay on the card until every question has one, and "Confirm" then sends them one question at a time, each with its question id

#### Scenario: Skip

- **WHEN** the user taps Skip
- **THEN** one empty answer without a question id is sent, which cancels the whole request, and the card then shows "Skipped"

#### Scenario: Answered

- **WHEN** every answer was accepted
- **THEN** the card lists each question with its answer and has no controls

#### Scenario: Partial failure in a batch

- **WHEN** sending one question of a batch fails after earlier ones were accepted
- **THEN** the card stays open with "Could not send your answer. Try again.", and retrying sends the whole batch again from its first question
- **AND** resending an answer the gateway already accepted is harmless, because the gateway stores batch answers per `question_id` and overwrites them in place until the last question is answered (`clarify.lock`, and `clarify.respond` with a `question_id` on gateways from before server-to-client requests)

#### Scenario: Expired request

- **WHEN** the gateway answers a `clarify.respond` with status `expired`, or an expire event arrives, or the reply ends unanswered
- **THEN** the card shows "This request timed out" and has no controls

### Requirement: Requests the app cannot answer

The system SHALL show a request for a secret value or a sudo password, whether it arrives as the events `secret.request` and `sudo.request` or as the server-to-client requests `secret` and `sudo`, as a card "Hermes needs something else" in the reply, saying that Hermes asked for "a secret value, such as an API key" or "your sudo password", that this app cannot ask for it yet, and that it can be answered in the Hermes terminal or dashboard, with a "Skip" button. The system SHALL NOT ask the user for, collect, store or send a secret or password, and SHALL NOT show the request's prompt, variable name, metadata or command. It SHALL answer a secret or sudo request only when the user taps "Skip", and then only with an empty value, which tells Hermes to carry on without it.

#### Scenario: Sudo request

- **WHEN** a `sudo.request` event or a `sudo` server-to-client request arrives
- **THEN** a card titled "Hermes needs something else" is added to the reply, saying Hermes asked for your sudo password, that the app cannot ask for it yet, and to answer it in the Hermes terminal or dashboard

#### Scenario: Secret request

- **WHEN** a `secret.request` event or a `secret` server-to-client request arrives with a prompt and a variable name
- **THEN** the card says Hermes asked for a secret value, such as an API key, and shows neither the prompt nor the variable name

#### Scenario: Nothing is collected

- **WHEN** the card is shown
- **THEN** it has no text field and one button, "Skip", and nothing is sent until the user taps it

#### Scenario: Skipping

- **WHEN** the user taps "Skip" on a pending card
- **THEN** an empty answer is sent for that request, the button is disabled while it is in flight, and once sent the card reads "You skipped this request" with no button

#### Scenario: Skipping a request that already ended

- **WHEN** the user taps "Skip" and the gateway no longer waits for the request
- **THEN** the card is locked and shows "This request timed out"

#### Scenario: Skip fails

- **WHEN** sending the empty answer throws
- **THEN** the card shows "Could not send your answer. Try again." and the button is usable again

#### Scenario: No thinking indicator

- **WHEN** the request is pending
- **THEN** the thinking indicator is hidden

#### Scenario: Expiry

- **WHEN** a `secret.expire` or `sudo.expire` event, or a `request.cancel` event, names the request
- **THEN** only that pending card is locked and shows "This request timed out" instead of where to answer
- **AND WHEN** the reply completes or its stream breaks
- **THEN** every such card still pending is locked as expired

### Requirement: Opening a thread from a notification

The system SHALL open the thread named by a tapped notification, or by the notification that launched the app, when it belongs to the profile the chat is showing. A tap that arrives while the thread list is loading SHALL be held and applied once the list has loaded, ahead of the launching notification. When the thread cannot be opened, the system SHALL show "Could not open that chat." Opening a thread this way SHALL close the thread drawer when it is open and SHALL NOT close any other screen. The behaviour of notifications themselves is specified in the notifications spec.

#### Scenario: Tap opens the thread

- **WHEN** a notification for a listed thread is tapped
- **THEN** that thread is opened

#### Scenario: Other profile

- **WHEN** the notification carries another profile than the chat's
- **THEN** the open thread does not change and "Could not open that chat." is shown
- **AND WHEN** it carries no profile
- **THEN** it still matches on the thread id alone

#### Scenario: Thread not listed

- **WHEN** the thread is not in the list
- **THEN** a tap changes nothing and a launch stays on the welcome view
- **AND** "Could not open that chat." is shown

#### Scenario: Tap while threads load

- **WHEN** a notification is tapped while the thread list is loading
- **THEN** its thread is opened when the list has loaded

#### Scenario: Another screen is open

- **WHEN** a notification is tapped while Profiles or Bots is open over the chat
- **THEN** the thread is selected and that screen stays open

### Requirement: Mock data fallback

The system SHALL show built-in sample threads when the chat screen has no repository, and SHALL answer sends with a canned reply when there is no transport.

#### Scenario: No repository

- **WHEN** the chat screen has no repository (no signed-in API client and none supplied)
- **THEN** it shows three sample threads with the first selected, including a sample tool call card, and offers no rename, pin, archive or delete actions

#### Scenario: No transport

- **WHEN** a message is sent and there is no transport
- **THEN** a placeholder reply quoting the user's message appears after 900 ms and the reply is finished

#### Scenario: Transport present

- **WHEN** a transport is present
- **THEN** no canned reply is produced

### Requirement: Backend contract

The system SHALL use the following dashboard routes, JSON-RPC methods and events for chat, and SHALL parse session rows leniently, skipping rows that do not fit. The minimum Hermes is the ref pinned for the contract test (`7b3c7aef`); behaviour that needs a newer Hermes SHALL degrade to the pinned behaviour.

#### Scenario: REST routes

- **WHEN** the chat reads or changes threads
- **THEN** it uses `GET /api/sessions` (`limit`, `offset`, `order=recent`, `archived=exclude`, `profile`; response `sessions` and optionally `total`), `GET /api/sessions/{id}/messages` (`profile`, `limit`, `offset`, `order`; response `messages`), `PATCH /api/sessions/{id}` (body with `title`, `pinned` or `archived`, and `profile`) and `DELETE /api/sessions/{id}` (`profile`)
- **AND** it uses `GET /api/profiles/active` to learn which profile to list, `POST /api/auth/ws-ticket` (response `ticket`) and `GET /` (the `__HERMES_SESSION_TOKEN__` value) to obtain socket credentials

#### Scenario: Row fields

- **WHEN** a session row is parsed
- **THEN** `id`, `title`, `preview`, `last_active`, `started_at` and `pinned` are read
- **AND** a message row's `id`, `role`, `content`, `timestamp` and `tool_calls` are read, and a loaded message's id is `<session id>-<row id>`

#### Scenario: JSON-RPC methods

- **WHEN** the chat talks over `/api/ws`
- **THEN** it requests `session.create` (optional `profile`), `session.resume` (`session_id`, optional `profile`; the result's `session_id`, `running`, `inflight.assistant`, `open_requests` and `messages` are read), `prompt.submit` (`session_id`, `text`, optional `queued`; the result's `status` is read), `session.events.since` (`session_id`, `last_seen`; result `events`, `latest_seq`, `truncated`, `epoch`, `open_requests`), `session.active_list`, `gateway.ping` (any answer counts), `approval.respond` (`session_id`, `request_id`, `choice`; a `resolved` result above zero means accepted) and `clarify.respond` (`request_id`, `answer`, optional `question_id`; a `status` of `expired` means not accepted), `client.capabilities` (`server_requests`) and `clarify.lock` (`request_id`, `question_id`, `answer`; a `status` of `expired` means not accepted) and `session.interrupt` (`session_id`; a `status` of `interrupted` means a running turn was stopped), as JSON-RPC 2.0 with integer ids
- **AND** the gateway binds a session to the profile it was created or resumed under, so `prompt.submit` and the answer calls carry no profile
- **AND** it answers a secret or a sudo request only to skip it: `sudo.respond` (`request_id`, `password` empty) or `secret.respond` (`request_id`, `value` empty), where a `status` of `expired` means not accepted

#### Scenario: Unknown profile

- **WHEN** `session.create` or `session.resume` carries a `profile` that names no profile on the host
- **THEN** a Hermes newer than the ref pinned for the contract test answers with the JSON-RPC error 4064 and a message naming the profile; the system treats that code as "the selected profile no longer exists" and reads nothing else from the error
- **AND** an older Hermes may drop the socket instead, which the system treats as any other socket drop

#### Scenario: Server-to-client requests

- **WHEN** the gateway sends a JSON-RPC request with a string id and a `method`
- **THEN** `approval` (`session_id`, `command`, `description`, `choices`) shows an approval card, and `clarify` (`session_id` with either `question`, `choices`, `multi_select` or a `questions` list of `qid`, `question`, `choices`, `multi_select`) shows a clarify card, both keyed by the request's `id`
- **AND** `secret` and `sudo` show the card for requests the app cannot answer, reading nothing but the `id` and the session
- **AND** any other method is answered at once with the JSON-RPC error -32601 "method not found" when its `session_id` is a runtime session this app has a reply in flight for
- **AND** an unhandled request for any other session is neither shown nor answered, because another client attached to that session may answer it, and the first response settles it for all of them
- **AND** a request whose `session_id` is not the reply's runtime session is left alone

#### Scenario: Answering a server-to-client request

- **WHEN** the user answers an approval
- **THEN** a response frame `{id, result: {choice}}` is sent with the request's id, on whichever connection is open; the gateway matches answers by id, not by connection
- **AND WHEN** the user answers a single clarify question
- **THEN** a response frame `{id, result: {answer}}` is sent, the answer being the JSON-encoded list for a multi-select question
- **AND WHEN** the user answers one question of a batch
- **THEN** `clarify.lock` is requested with the request's id as `request_id`, and its result decides whether the answer was accepted
- **AND WHEN** the user skips a `secret` or `sudo` request
- **THEN** a response frame `{id, result: {value: ''}}` is sent with the request's id
- **AND WHEN** the user skips a whole batch
- **THEN** a response frame with an empty result is sent with the request's id, and `clarify.lock` is not requested

#### Scenario: Events

- **WHEN** the gateway pushes an `event` notification
- **THEN** its `type` is mapped as follows: `message.start` (reply started), `message.delta` (`text`), `message.interim` (`text`, `already_streamed`), `tool.start` (`name`, `context`), `tool.complete` (`name`, `result.error`), `session.title` (`title`), `message.complete` (`text`, `status`, `error`, `partial`, `response_previewed`, `response_reused`, `response_transformed`; status `error` marks a failed reply and `interrupted` a stopped one), `error` (`message`), `session.info` (`running`, `stored_session_id`), `status.update` (`kind`, `text`), `approval.request` (`request_id`, `command`, `description`, `choices`), `clarify.request` (`request_id` with either `question`, `choices`, `multi_select` or a `questions` list of `qid`, `question`, `choices`, `multi_select`), `secret.request` and `sudo.request` (`request_id` only; the prompt, variable name and metadata are not read), `approval.expire`, `clarify.expire`, `secret.expire` or `sudo.expire` (`request_id`), `request.cancel` (`id`, the id of a server-to-client request), and the session-less broadcast `approval.cancelled` (`payload.session_id`, `payload.request_ids`)
- **AND** the event's `seq` (in `params`, rising per runtime session) is read when present
- **AND** `thinking.delta` (`text`) is read only for the status line, and other event types are ignored

#### Scenario: Socket closes

- **WHEN** the socket closes
- **THEN** all pending requests fail with a "connection closed" error, later requests fail at once, and frames that are not JSON-RPC are ignored

### Requirement: Stopping a reply

The system SHALL, while a reply is in flight in the open thread, show a bar above the composer saying "Hermes is replying…" with a "Stop" button, and SHALL ask the gateway to interrupt that thread's running turn when the user taps it. The reply SHALL end as a completed reply that keeps what had streamed, or reads "Stopped." when nothing had, and SHALL NOT be shown as failed. A stopped reply that kept streamed text SHALL be marked "Stopped" under it, so it does not read as a finished answer. The bar SHALL NOT be shown when no reply is in flight, and sending SHALL work again once the reply has ended.

#### Scenario: Stop while replying

- **WHEN** a reply is in flight in the open thread and the user taps "Stop"
- **THEN** the running turn of that thread is interrupted and the button is disabled while the request is in flight

#### Scenario: The reply ends as stopped

- **WHEN** the gateway completes the turn with the status `interrupted`
- **THEN** the reply keeps its streamed text, or reads "Stopped." when it had none, and the bar disappears

#### Scenario: A stopped reply with text is marked

- **WHEN** the user stops a reply after some text had streamed
- **THEN** the reply keeps that text and shows "Stopped" under it
- **AND WHEN** a reply completes without being stopped
- **THEN** no such mark is shown

#### Scenario: Sending again

- **WHEN** a reply was stopped and the user sends another prompt in that thread
- **THEN** the prompt is sent

#### Scenario: Nothing is replying

- **WHEN** no reply is in flight in the open thread
- **THEN** no bar and no "Stop" button are shown

#### Scenario: Nothing is running any more

- **WHEN** the gateway reports that no turn was running
- **THEN** nothing changes and no error is shown

#### Scenario: Stop fails

- **WHEN** sending the interrupt fails
- **THEN** "Could not stop the reply. Try again." is shown and "Stop" stays available

### Requirement: Shared content is attached and sent

The system SHALL accept content shared into the app while the chat is open or before it opens: shared text SHALL go into the composer and shared files SHALL be listed as removable attachments above it. Attachments SHALL be sent to Hermes with the message, as the `chat-attachments` spec describes, and SHALL then be cleared from the composer.

#### Scenario: Shared text prefills the composer

- **WHEN** text is shared and the composer is empty
- **THEN** the text fills the composer
- **AND WHEN** the composer already holds a draft
- **THEN** the shared text is appended on a new line

#### Scenario: Shared files become chips

- **WHEN** files are shared
- **THEN** each shows as a chip with its name and a remove control, and attachments alone are enough to send

#### Scenario: Files are sent with the message

- **WHEN** the user sends with attachments
- **THEN** the attachments are sent to Hermes with the message and cleared from the composer

### Requirement: Reasoning

The system SHALL show the model's reasoning, when there is any, as blocks in the order it happened: the reasoning before each tool call sits above that call's card, and the reasoning after the last call sits below the cards and above the text. Each block SHALL be folded by default and open and close when tapped. A block SHALL read "Thinking…" while the reply is pending and "Reasoning" once it has ended. A reply without reasoning SHALL have no block. The app SHALL ask Hermes to show that reasoning for the chats it runs, as its Settings switch says, since Hermes sends `reasoning.delta` only while its reasoning display is on.

#### Scenario: Reasoning streams in

- **WHEN** the gateway sends `reasoning.delta` events for the running turn
- **THEN** their `text` is appended to the reasoning after the last tool call, or before the first when there is none, in order
- **AND WHEN** it sends `reasoning.available`, a preview of the reply text sent after the model answered
- **THEN** its `text` is shown as that reasoning only when no reasoning and no reply text streamed since the last tool call, and never replaces reasoning that streamed

#### Scenario: The app asks for the reasoning it shows

- **WHEN** the app creates or resumes a session for a send
- **THEN** it asks `config.set key=reasoning` for `show` or `hide` — Hermes' own `/reasoning show|hide`, which sets the profile's display and that live session's flag in one call — once per session and connection, and again when the switch changes
- **AND WHEN** the gateway refuses that call or does not answer it
- **THEN** the send goes on and the reply shows whatever the session itself sends

#### Scenario: Reasoning sent with the completion

- **WHEN** `message.complete` carries a `reasoning` string and no reasoning streamed during the turn, before or after any tool call
- **THEN** it is shown where a loaded thread shows it: above the calls of the turn's last tool step (the calls after the last text written between them) when the turn called tools, else above the text

#### Scenario: A reply that shared no reasoning

- **WHEN** a live reply ends and no reasoning arrived during it or with its completion
- **THEN** the waiting row it showed while pending is removed, so the reply has no reasoning block

#### Scenario: A tool call ends a block of reasoning

- **WHEN** a tool starts after reasoning arrived
- **THEN** that reasoning stays above the tool's card, and reasoning that arrives after it opens a new block below the card

#### Scenario: Reasoning does not end the wait

- **WHEN** reasoning arrives and no reply text has
- **THEN** the reply is still pending, and no reply text is shown

#### Scenario: Loaded thread

- **WHEN** a session message row carries a `reasoning` string
- **THEN** that message shows it in a reasoning block, above its first tool call when the row has tool calls, and a `reasoning` that is not a string is read as none

#### Scenario: Spinner text is not reasoning

- **WHEN** the gateway sends `thinking.delta`
- **THEN** nothing is shown for it

### Requirement: Reply actions

The system SHALL show an action bar below the text of a finished assistant reply, and none below a reply that is still being written or below a message of the user. The bar SHALL offer Copy, which puts the reply's text on the clipboard and shows a tick in place of its icon for two seconds, and, on the latest reply of the open thread only, Try again, which sends the text of the thread's last prompt again as a new turn, without its files, and is not offered when that prompt had no text. A failed reply SHALL offer Try again but not Copy. Try again SHALL NOT be offered while a reply is being written, and SHALL NOT touch the composer or its attachments.

#### Scenario: Copy

- **WHEN** the user taps Copy under a reply
- **THEN** the reply's text is on the clipboard and the icon shows a tick until two seconds have passed

#### Scenario: Try again

- **WHEN** the user taps Try again under the latest reply
- **THEN** the text of the thread's last prompt is sent again to the same thread without its files, and what the user had typed and attached in the composer is kept

#### Scenario: Only the latest reply

- **WHEN** a newer reply has finished in the thread
- **THEN** the earlier replies offer Copy only

#### Scenario: Still being written

- **WHEN** a reply is streaming
- **THEN** no action bar is shown under it, and no reply offers Try again

#### Scenario: Failed reply

- **WHEN** a reply ended in error
- **THEN** it offers Try again and no Copy

### Requirement: Follow-up chips

The system SHALL show three chips below the action bar of the latest reply of the open thread, reading "Explain in more detail", "Give an example" and "Summarize this", and SHALL send the chip's text as a prompt in that thread when the user taps one. The chips SHALL NOT be shown under an earlier reply, under a reply that is still being written or under a failed reply, and SHALL NOT change with the reply.

#### Scenario: Tapping a chip

- **WHEN** the user taps "Give an example"
- **THEN** "Give an example" is sent as a new turn in the open thread

#### Scenario: Only the latest reply

- **WHEN** a newer reply finishes, or the latest one failed
- **THEN** the earlier reply shows no chips

### Requirement: Sending a message and queueing

The system SHALL append the user's message and a thinking placeholder for the assistant reply to the transcript at once when the user sends, and SHALL clear the composer. Blank text with no attachments SHALL NOT be sent. On a thread that has a pending reply, meaning a reply that is thinking or streaming, including one that waits for the user to answer an approval or clarify request, the system SHALL queue the message instead of sending it (see "Queued messages"). Other threads SHALL NOT be affected.

#### Scenario: Send shows prompt and placeholder

- **WHEN** the user sends "hello"
- **THEN** the transcript shows "hello" and a thinking placeholder, and the composer is emptied

#### Scenario: Enter sends

- **WHEN** the user presses Enter in the composer
- **THEN** the message is sent
- **AND WHEN** the user presses Shift+Enter
- **THEN** a line break is added and nothing is sent

#### Scenario: Whitespace-only message

- **WHEN** the composer holds only whitespace and there are no attachments
- **THEN** nothing is sent

#### Scenario: Send button state

- **WHEN** the composer is empty and there are no attachments
- **THEN** the send button is disabled
- **AND WHEN** there are attachments, even with no text
- **THEN** it is enabled

#### Scenario: Overlapping sends

- **WHEN** the user sends in several threads while an earlier reply in another thread is still streaming
- **THEN** every reply streams into its own place beside its own prompt

#### Scenario: Queued while the reply streams

- **WHEN** the user sends again in a thread whose reply is still streaming
- **THEN** nothing is sent yet, the message is queued and the composer is emptied

#### Scenario: Queued while a request is pending

- **WHEN** the reply waits on an approval or clarify request that is not answered yet
- **AND WHEN** the user sends again in that thread
- **THEN** nothing is sent yet and the message is queued

#### Scenario: Allowed after completion

- **WHEN** the reply in a thread has completed
- **AND WHEN** the user sends again in that thread
- **THEN** the message is sent

#### Scenario: Allowed after a broken stream

- **WHEN** the reply stream of a thread broke and the reply is marked failed
- **AND WHEN** the user sends again in that thread with nothing queued
- **THEN** the message is sent

#### Scenario: Other thread unaffected

- **WHEN** a thread has a pending reply
- **AND WHEN** the user switches to another thread and sends
- **THEN** the message is sent under that other thread

### Requirement: Queued messages

The system SHALL hold the messages queued on a thread, text and attachments, in the order they were sent, and SHALL show those of the open thread above the composer, each with a control to remove it. While the thread's reply is pending the composer's hint SHALL read "Queue a message…". When a reply ends normally, whether it answered a prompt or was a turn Hermes started on its own, and no reply is pending, the system SHALL send the first queued message as a new turn and remove it from the queue, once the gateway reports the session settled (`session.info` with `running` false) or 2 seconds after the completion when no such report comes. A queued message SHALL be submitted with `queued: true`. When a reply is stopped by the user or fails, the queue SHALL pause: nothing more is sent on its own, and the queue SHALL offer "Send now", which sends its first message. A message sent on a thread whose queue is paused SHALL join the end of the queue, and the first queued message SHALL be sent. An attachment that cannot be sent SHALL be refused when the message is queued, as for a direct send. The queue SHALL be committed to protected local storage before the composer is cleared and SHALL survive restart and profile reload under the same server, account, profile, and conversation identity. Restored queues SHALL remain paused until explicitly reviewed and sent by the user. Their restored state SHALL override automatic draining, settle timers, and the rule that a new prompt on a paused live queue sends its first entry. New prompts added to a restored queue SHALL remain paused. Switching away from a profile SHALL pause its local queue until the user returns and reviews it. A queue commit failure SHALL keep the composer content and SHALL report that the prompt was not queued. The queue SHALL NOT use any backend route or RPC method beyond those of a direct send (`session.resume`, `prompt.submit`).

#### Scenario: Queued message shown

- **WHEN** the user sends "next" while the reply is streaming
- **THEN** "next" is listed above the composer and is not in the transcript yet

#### Scenario: Sent when the reply completes

- **WHEN** two messages are queued during the current app visit and the reply completes
- **THEN** the first queued message is sent and moves into the transcript with a thinking placeholder
- **AND** the second stays queued until that reply completes, and is then sent

#### Scenario: Fresh messages after recovered work is handled

- **GIVEN** session recovery suspended a queue for explicit review
- **WHEN** its last recovered entry is explicitly sent and accepted, or removed
- **AND WHEN** a fresh message is queued during the next reply
- **THEN** the fresh message is sent automatically after successful completion and session settlement

#### Scenario: Sent only once the session settled

- **WHEN** a message is queued during the current app visit and the reply completes
- **THEN** nothing is submitted until the gateway reports the session not running, or 2 seconds have passed
- **AND** the message is then submitted with `queued` set to true

#### Scenario: Waits for a turn Hermes starts

- **WHEN** Hermes runs a turn of its own after a reply, such as a goal continuation
- **AND WHEN** the user sends in that thread during it
- **THEN** the message is queued and sent once that turn completes

#### Scenario: Paused by stop

- **WHEN** a message is queued and the user stops the reply
- **THEN** the message is not sent and the queue offers "Send now"
- **AND WHEN** the user taps "Send now"
- **THEN** the message is sent

#### Scenario: Paused by a failure

- **WHEN** a message is queued and the reply fails
- **THEN** the message is not sent and the queue offers "Send now"
- **AND WHEN** a stop of that reply is still unanswered and the gateway then answers that nothing was running
- **THEN** the queue stays paused

#### Scenario: A stop that finds nothing running

- **WHEN** a message is queued, the user stops the reply, and the turn ends on its own before the stop is answered
- **AND** the gateway answers that nothing was running
- **THEN** the queued message is sent as after a normal settle
- **AND WHEN** an earlier stop of the same reply was confirmed, or the reply failed
- **THEN** the queue stays paused

#### Scenario: Send on a paused queue

- **WHEN** a live queue paused by a stop or failure has "first" queued
- **AND WHEN** the user sends "second"
- **THEN** "first" is sent and "second" stays queued

#### Scenario: Removed from the queue

- **WHEN** the user removes a queued message
- **THEN** it is no longer listed and is never sent

#### Scenario: Queue belongs to its thread

- **WHEN** a thread has queued messages and the user opens another thread
- **THEN** the other thread shows no queue, and the first thread's queue is sent there when its reply completes

#### Scenario: A sent queued message comes into view

- **WHEN** the user is at the bottom of the thread and a queued message is sent after a long reply
- **THEN** the transcript shows the new message and follows its reply

#### Scenario: Restart requires review

- **WHEN** the app restarts with locally unsent records for the selected conversation
- **THEN** their text and retained attachments appear in FIFO order with a review-required state
- **AND** completion or settle events do not send them

#### Scenario: New prompt on restored queue

- **WHEN** the user adds another prompt to a restored queue
- **THEN** it joins the end without sending any restored entry

#### Scenario: Profile reload

- **WHEN** a profile reload replaces conversation objects
- **THEN** recovered records bind to their original conversation identities and remain paused

#### Scenario: Commit failure preserves input

- **WHEN** a queue write fails before commitment
- **THEN** the composer retains its text and attachments and reports that queueing failed

#### Scenario: Review and send

- **WHEN** the user explicitly sends a reviewed unsent entry while its original session is available
- **THEN** only the first eligible entry is submitted using the existing send protocol
- **AND** the rest of the restored queue still waits for explicit sending

#### Scenario: Missing or deleted conversation

- **WHEN** the original conversation is unavailable or a profile no longer exists
- **THEN** its recovered queue is not rebound to a new conversation and is not submitted

#### Scenario: App Lock

- **WHEN** App Lock is active
- **THEN** recovered prompt text and attachments remain hidden until the app is unlocked

### Requirement: Thread sections on macOS

On macOS the sidebar SHALL list the threads under section headers: Pinned (every pinned thread), Today, Yesterday, Previous 7 days, Previous 30 days and Older (by the thread's last activity, by calendar day). Empty sections SHALL be left out, and each section SHALL keep the sidebar's order. A click on a header SHALL fold its section away or open it again, and which sections are folded SHALL be remembered across launches. Thread rows SHALL be 28 pt high; under the pointer a row SHALL show an Archive button (for a thread the dashboard holds) and a More button. More and a secondary click SHALL open the thread's menu: "Open in New Window" (only where the app can open one), "Rename…", "Pin" or "Unpin", "Copy Transcript", "Archive" and "Delete…", in that order, with the shortcuts ⌥⌘O, ⇧⌘P and ⌘⌫ shown beside their items. A thread the dashboard does not hold SHALL offer only "Copy Transcript". Other platforms SHALL keep the flat list.

#### Scenario: Navigation and threads remain usable in a short Mac window

- **WHEN** the profile switcher and destinations leave less than one thread row of space in the sidebar
- **THEN** the destinations scroll independently of thread history so a thread row can still be selected
- **AND** the account footer stays visible

#### Scenario: Sections by recency

- **WHEN** the sidebar holds a pinned thread, threads active today and a thread active three months ago
- **THEN** they appear under Pinned, Today and Older, and no Yesterday, Previous 7 days or Previous 30 days header is shown

#### Scenario: A folded section stays folded

- **WHEN** the user clicks the Today header and relaunches the app
- **THEN** the threads of today are still hidden until the header is clicked again

#### Scenario: Archive from the row

- **WHEN** the user points at a row and clicks its Archive button
- **THEN** the thread is archived as from its menu

#### Scenario: Paging still works

- **WHEN** the user scrolls to the end of a sectioned list with more pages
- **THEN** the next page is loaded and its threads join their sections

### Requirement: Copying a transcript

The thread menu SHALL offer to copy a thread's transcript to the clipboard as Markdown: a `## You` or `## Hermes` heading above each turn that has text, turns with only attachments or tool calls left out. For a thread whose messages are not loaded, the system SHALL read its whole history from the dashboard first; for a loaded thread it SHALL use the loaded messages and read only the older pages not loaded yet. The user SHALL be told "Transcript copied", or "Could not copy the transcript" when the history cannot be read.

#### Scenario: A thread that is not open

- **WHEN** the user copies the transcript of a thread they have not opened
- **THEN** its messages are read from the dashboard and copied as Markdown

#### Scenario: The open thread

- **WHEN** the user copies the transcript of the open thread, whose messages are all loaded
- **THEN** nothing is read from the dashboard again

### Requirement: Searching from a Mac toolbar

On macOS the chat SHALL be searched from the window's toolbar instead of the sidebar: a field in a large window (1000 points and wider), a search button that opens the field in a narrower one. ⌘F SHALL open the search and put the cursor in the field; Escape and the field's clear button SHALL end it. While a search is open the sidebar SHALL show its results in place of the destinations and threads. The sidebar SHALL have no search field and no New chat row there; New Chat is a toolbar button.

The results SHALL offer two scopes, "This profile" and "All profiles", when the server lists profiles. All profiles SHALL search every profile with `GET /api/sessions/search?profile=<name>` at the same time and merge the results newest first; a profile whose search fails SHALL be left out, and the search SHALL fail only when every profile fails. Hits SHALL be grouped into Chats (the title holds the query) and Messages (the rest), each with its count, and each hit SHALL show its title, when it was last active and two lines of matched text with the matches emphasised. A hit from another profile SHALL name that profile before its text, and opening it SHALL switch to that profile and open the chat. With an empty field the results SHALL list the last five searches, which are kept across launches; opening a hit or pressing Return in the field SHALL add the query to them. No hits SHALL read "No results for “<query>”".

#### Scenario: Command-F

- **WHEN** the user presses ⌘F with the chat in front
- **THEN** the search field takes the cursor and the sidebar lists the recent searches

#### Scenario: Results replace the sidebar

- **WHEN** the user types a query and pauses
- **THEN** the sidebar shows the hits under Chats and Messages, and Escape brings the destinations and threads back

#### Scenario: All profiles with one failing

- **WHEN** the user picks All profiles and one profile's search fails
- **THEN** the hits of the other profiles are shown, newest first

#### Scenario: A hit from another profile

- **WHEN** the user opens a hit found in the profile "work" while "default" is active
- **THEN** the chat switches to "work" and opens that chat

### Requirement: Mac chat toolbar

On macOS the chat's toolbar SHALL show the open chat's title (or "Pocketwing") over a line "<profile> · <model>" (the chat's model choice, else the profile's default; parts that are unknown left out), then New Chat (⌘N), Copy Transcript, Connection Details and the search. In a window narrower than 760 points Copy Transcript and Connection Details SHALL be in a "…" menu.

#### Scenario: Compact toolbar

- **WHEN** the window is 680 points wide
- **THEN** the toolbar shows New Chat, a "…" menu holding Copy Transcript and Connection Details, and a search button

### Requirement: Sidebar of a compact Mac window

On macOS the sidebar SHALL stay beside the content down to a window width of 760 points. In a narrower window it SHALL not be docked; the toolbar's sidebar button and ⌃⌘S SHALL open it over the content, with a scrim that closes it, and picking a thread, a search hit or a destination SHALL close it. Opening a search in a compact window SHALL open the sidebar for the results. Whether the docked sidebar is hidden SHALL not change through a compact window.

#### Scenario: Overlay closes on a pick

- **WHEN** the user opens the sidebar in a 700 point window and picks a thread
- **THEN** the thread opens and the sidebar closes

#### Scenario: Navigation in a short non-chat window

- **WHEN** a short Mac window shows Schedules and its profile switcher and destinations do not fit between the sidebar header and account footer
- **THEN** those controls scroll within the available space and the account footer remains visible

### Requirement: Conversation windows (macOS)

On macOS the system SHALL let the user open a chat the dashboard holds in a window of its own, from the thread's "Open in New Window" action (⌥⌘O) or by double-clicking the thread in the sidebar. The window SHALL show only that chat: a toolbar with the chat's title and "<profile> · <model>" below it, the messages and the composer, without the sidebar. Its toolbar SHALL offer Show in Main Window, Pin or Unpin (⇧⌘P), Share and a menu with Rename, Copy Transcript, Archive and Delete. The window SHALL stay on the profile the chat was opened from, whatever profile the main window switches to. Opening a chat that already has a window SHALL bring that window to the front. The Window menu SHALL list the open conversation windows; while one is key, the menu bar's window and chat commands SHALL act on it, ⌘0 SHALL bring back the main window and ⌘W SHALL close the conversation window. A chat that has a window SHALL be followed there only: selecting it or sending in it from the main window SHALL bring its window up instead. The open conversation windows SHALL be opened again, in their last frames, the next time the app connects to the same verified server/account owner. Legacy gated records without ownership proof SHALL NOT restore. Signing out or changing server SHALL close them and forget them; a session that expires SHALL close them immediately and reopen matching targets only after the same verified owner signs in. Another owner or missing proof SHALL discard old targets. On other platforms none of this is offered.

A conversation window SHALL NOT read stored tokens or refresh the session itself: it SHALL get the headers for each request from the main window, which stays the only part of the app that refreshes the session.

The system SHALL rely on the same routes as the main window: `GET /api/sessions`, `GET /api/sessions/{id}`, `GET /api/sessions/{id}/messages`, the session housekeeping routes and the `/api/ws` socket, all with `profile=<name>`.

#### Scenario: Open a chat in its own window

- **WHEN** the user picks "Open in New Window" for a chat in the sidebar
- **THEN** a new window shows that chat's messages and composer, with the chat's title and its profile and model in the toolbar, and no sidebar

#### Scenario: The window keeps its profile

- **WHEN** a chat from profile A is open in its own window and the user switches the main window to profile B
- **THEN** the conversation window still shows the chat from profile A and sends to profile A

#### Scenario: The same chat is not opened twice

- **WHEN** the user opens a chat in a new window while it already has one
- **THEN** the existing window comes to the front and no second window opens

#### Scenario: Show in main window

- **WHEN** the user picks Show in Main Window in a conversation window
- **THEN** the main window comes to the front with that chat selected, switching to the chat's profile if needed

#### Scenario: A reply sent in one window shows in the other

- **WHEN** the user sends a message in a conversation window and, after the reply, makes the main window key
- **THEN** the main window shows the message and the reply in that chat

#### Scenario: Deleted in its window

- **WHEN** the user deletes the chat from its conversation window
- **THEN** the window closes, and the chat is gone from the main window's list once that window is key again

#### Scenario: Windows come back after a relaunch

- **WHEN** the user quits the app with two conversation windows open and launches it again for the same verified owner
- **THEN** both windows open again where they were, each on its own chat and profile

#### Scenario: Sign-out closes the windows

- **WHEN** the user signs out in the main window
- **THEN** every conversation window closes and none is opened again on the next launch

#### Scenario: Handoff follows the key window

- **WHEN** a conversation window is the key window
- **THEN** Handoff offers that window's chat, and once the main window is key again it offers the main window's chat

#### Scenario: A handed-over chat that has a window

- **WHEN** another device hands over a chat that is open in a conversation window
- **THEN** that window comes to the front and the main window does not open the chat

#### Scenario: The main window leaves a windowed chat to its window

- **WHEN** the user selects, in the main window's sidebar, a chat that is open in a conversation window
- **THEN** that window comes to the front and the main window does not open the chat

#### Scenario: Windows come back after the session expires

- **WHEN** the session expires while conversation windows are open and the same verified owner signs in again
- **THEN** the windows close, and open again once that owner is verified and preceding native teardown completes

#### Scenario: Only the current server's windows get credentials

- **WHEN** a window opened for another server, or one the main window does not know, asks for request headers
- **THEN** it gets none and is closed

#### Scenario: A conversation window never refreshes the session

- **WHEN** a request from a conversation window gets a 401
- **THEN** the window asks the main window for new headers, naming the ones that failed, retries once with them, and the main window refreshes the session only if those were its current token

#### Scenario: Another account uses the same server
- **WHEN** another verified user, organization, or provider signs in at the same normalized server
- **THEN** previous-owner windows and saved targets do not restore or receive credentials

#### Scenario: Ownership cannot be proved
- **WHEN** a gated session lacks a nonempty verified user ID or a saved gated window lacks owner metadata
- **THEN** it cannot restore that window or provide its credentials

#### Scenario: Old saves finish during departure
- **WHEN** old window metadata is being written as the user explicitly signs out or changes server
- **THEN** forgetting is ordered after that write and old targets cannot return on the next sign-in

### Requirement: Turn settling

The system SHALL end a reply's turn on whichever comes first: `message.complete`, an `error` event with no completion before the session settles, or `session.info` with `running` false. A live turn with no frame for 45 seconds SHALL be checked with `session.active_list` and ended only when the session is no longer listed as running.

#### Scenario: Settled without a completion

- **WHEN** a reply has started and `session.info` arrives with `running` false before any completion
- **THEN** the reply ends keeping its streamed text, empty placeholders are removed, open input requests are locked as expired, and running tools are settled
- **AND WHEN** a completion for that turn arrives later
- **THEN** it lands on the same reply and does not create a second one

#### Scenario: Stale report before the turn began

- **WHEN** `session.info` with `running` false arrives within 15 seconds of `prompt.submit` and before `message.start`
- **THEN** the reply is not ended

#### Scenario: A silent live turn

- **WHEN** a reply in flight receives no frame for 45 seconds
- **THEN** `session.active_list` is requested, and the reply is ended as for a broken stream only when its session is not listed as running
- **AND WHEN** the session is still listed as running
- **THEN** the reply keeps waiting

### Requirement: Submit outcome

The system SHALL read the `status` of `prompt.submit`. On `streaming` and `queued` the reply waits for its turn's events. On `redirected` or `steered` the server folded the text into the running turn, so the system SHALL end the new reply's placeholder without an error and leave the user's message in place.

#### Scenario: Folded into the running turn

- **WHEN** `prompt.submit` is answered with status `redirected` or `steered`
- **THEN** no thinking placeholder stays behind for that message, nothing is marked failed, and the running turn's reply goes on streaming

#### Scenario: Queued by the server

- **WHEN** `prompt.submit` is answered with status `queued`
- **THEN** the reply stays thinking until the server starts that turn with `message.start`

#### Scenario: The reply arrives before the submit answer

- **WHEN** `message.start` and deltas arrive before `prompt.submit` is answered
- **THEN** they stream into the reply as usual

### Requirement: Reconnecting a live reply

The system SHALL record the highest `seq` seen for each runtime session. When the socket drops while a reply is in flight, the system SHALL reconnect, rebind with `session.resume`, and replay missed events with `session.events.since`. Events at or below the recorded `seq` SHALL NOT be delivered twice. When replay cannot cover the gap, the reply SHALL be rebuilt from the server's state.

#### Scenario: Replay fills the gap

- **WHEN** the socket drops after event 7 of a running turn and the server's ring holds events 8 to 12
- **THEN** the system reconnects, rebinds the session, delivers events 8 to 12 once each, and goes on with live events from 13

#### Scenario: Live events overlap the replay

- **WHEN** live events arrive after rebinding while the replay is still being read
- **THEN** they are held until the replay is delivered, and any event whose `seq` was already delivered is dropped

#### Scenario: Replay truncated or server restarted

- **WHEN** `session.events.since` reports `truncated`, or its `epoch` differs from the one the recorded seqs were seen under
- **THEN** no replayed event is delivered, the reply's text is replaced by the resume result's `inflight.assistant` while the turn runs, or by the thread's stored messages read over REST once it ended
- **AND** live events the server sent after its `inflight` snapshot are still delivered on top of it, so no text streamed during the reconnect is lost; text the snapshot may already hold is delivered at most twice, never dropped
- **AND** over the turn's own messages in the resume result, each running call whose id a `tool` row names is settled as finished (by that id alone), while a call the result does not show finished stays running

#### Scenario: Turn ended while disconnected

- **WHEN** the resume result reports `running` false after a drop
- **THEN** the replayed events up to the completion are delivered, and when the completion is not among them, the reply ends with the last stored assistant message, as before

#### Scenario: Requests open across the drop

- **WHEN** the resume or replay result lists `open_requests`
- **THEN** each is shown once, keyed by its id, and a card already shown for that id is not duplicated

#### Scenario: Backoff

- **WHEN** reconnecting fails
- **THEN** the system waits a jittered, growing delay (300 ms base, 15 s cap) between attempts, and after 5 attempts or 60 seconds marks the reply as broken

### Requirement: Retrying a send before its prompt is submitted

When a send cannot open its socket, or the socket never answers its `session.create` or `session.resume`, the system SHALL try the socket and session again on a new connection, up to 3 attempts in all, waiting the reconnect backoff between them. An error the gateway answered with SHALL NOT be retried. `prompt.submit` SHALL NOT be sent again, since the gateway may have taken the prompt. A session call is safe to repeat: Hermes stores a session only on its first prompt.

#### Scenario: Network back within the retries

- **WHEN** the first attempt to open the socket fails and the second succeeds
- **THEN** the prompt is submitted once and the reply streams as usual

#### Scenario: Gateway rejects the session

- **WHEN** the gateway answers `session.create` with an error, such as an unknown profile
- **THEN** the send fails at once without another attempt

#### Scenario: Prompt never answered

- **WHEN** the gateway never answers `prompt.submit`
- **THEN** the send fails after the request timeout and the prompt is not sent again

#### Scenario: Still unreachable

- **WHEN** the socket cannot be opened on any of the 3 attempts
- **THEN** the send fails with the last error

### Requirement: Connection heartbeat

The system SHALL send `gateway.ping` every 15 seconds on an open connection while a reply is in flight or a thread is listened to, and SHALL treat the connection as dead when no frame of any kind has arrived for 45 seconds.

#### Scenario: Quiet but alive

- **WHEN** no event arrives for 30 seconds but each ping is answered
- **THEN** the connection stays open

#### Scenario: Dead socket

- **WHEN** no frame arrives for 45 seconds
- **THEN** the connection is closed, which starts a reconnect for any reply in flight

#### Scenario: Gateway without ping

- **WHEN** `gateway.ping` is answered with a JSON-RPC error
- **THEN** that answer counts as a sign of life

### Requirement: Turns the user did not submit

The system SHALL show a turn Hermes runs on a thread without a prompt from this app, such as a crash auto-continue after a resume or a goal continuation, as a reply in that thread, while the thread is open or listened to.

#### Scenario: Auto-continue after resume

- **WHEN** a resume reports `auto_continue` and a turn starts that the app did not submit
- **THEN** a new reply appears in the thread and streams as any other
- **AND** while that turn runs ahead of a prompt the user sent, its text, reasoning and tool calls stream live into a reply of its own, above the prompt (the order the server stores them in, so a later read of the thread agrees), while the prompt's reply keeps waiting until its own turn begins
- **AND** the approvals and questions the turn raises are shown on its reply and can be answered, and are withdrawn when the turn ends
- **AND** the prompt's reply says Hermes is finishing the interrupted turn until the turn ends
- **AND** the turn is shown once: it is not shown again when the send ends
- **AND** an idle report ends the turn only after it began, so an approval it waits on stays answerable
- **AND** taking back the prompt (Retry, Edit) leaves the turn that ran ahead of it

#### Scenario: A request ahead of the prompt's first frame

- **WHEN** the turn nobody submitted has ended and the next frame is an approval or question
- **THEN** it belongs to the prompt's own turn, is shown on its reply and stays answerable

#### Scenario: A send that gives up

- **WHEN** a prompt sent behind such a turn fails because the connection could not be restored
- **THEN** the thread is read again as soon as the send has failed, so that turn is shown once from the stored history, and the follow-ups do not replay it
- **AND** after that history the failed reply stays with its error and Retry, preceded by the prompt unless the history already holds it
- **AND** the failed turn goes once the user retries or sends again, or a later read finds an answer to that prompt
- **AND** a prompt that repeats an earlier one is told apart by its place among the prompts of the same text, so an older answered copy does not drop the failed turn

#### Scenario: Missed start of a chained turn

- **WHEN** after a completed reply the session's deltas or tool events arrive without a `message.start`
- **THEN** a new reply is opened for them instead of dropping them

#### Scenario: Two starts for one continuation

- **WHEN** a goal continuation sends `message.start` twice before its completion
- **THEN** one reply is shown

### Requirement: Thread moved by compression

The system SHALL follow a thread to its new stored session when `session.info` reports a `stored_session_id` different from the thread's id, so later sends, history reads and stops use the new id.

#### Scenario: Compression rotates the stored id

- **WHEN** `session.info` reports `stored_session_id` "stored-2" for a thread known as "stored-1", whether `running` is true or false
- **THEN** the thread keeps its place, title and transcript, and the next send resumes "stored-2"
- **AND** a reply still streaming is not ended by that report

### Requirement: Withdrawn approvals

The system SHALL lock an approval card as expired when an `approval.cancelled` broadcast names its request, or names its session without listing request ids. A broadcast for another session SHALL change nothing.

#### Scenario: Approvals cancelled by an interrupt

- **WHEN** `approval.cancelled` arrives with the reply's session id and the request's id in `request_ids`
- **THEN** that card is locked as expired

#### Scenario: Another session

- **WHEN** `approval.cancelled` names another session
- **THEN** no card changes

#### Scenario: A reconnect moved the reply to another session

- **WHEN** a reconnect resumes the reply on a new runtime session and a request opened before it is then withdrawn, by the broadcast or by the end of the turn that raised it
- **THEN** that card is locked as expired and can no longer be answered

### Requirement: Reply status line

The system SHALL show what a thinking reply waits on in place of "Thinking…": "Compacting the conversation…" for `status.update` of kind `compacting`, and the text of a `thinking.delta` that is an explained provider wait (it starts with ⏳, ⚠, ↻ or ⚙ followed by a phrase such as "waiting on", "loading", "no output", "rate limited" or "provider overloaded"). The next delta, tool event, completion or error SHALL clear it.

#### Scenario: Compacting

- **WHEN** a reply is thinking and `status.update` arrives with kind `compacting`
- **THEN** the indicator reads "Compacting the conversation…" until the next delta, tool event or completion

#### Scenario: Explained provider wait

- **WHEN** `thinking.delta` arrives with "⏳ waiting on local-model — 30s with no output yet"
- **THEN** the indicator shows that text
- **AND WHEN** a `message.delta`, `reasoning.delta`, `tool.start`, `message.complete` or `error` follows
- **THEN** the indicator reads "Thinking…" again, or is gone with the placeholder

#### Scenario: Spinner noise

- **WHEN** `thinking.delta` arrives with text that is not an explained wait, such as "◉_◉ cogitating..."
- **THEN** the indicator is unchanged, and an explained wait shown before is cleared

#### Scenario: Other status kinds

- **WHEN** `status.update` arrives with a kind other than `compacting`
- **THEN** the indicator is unchanged

### Requirement: What the background review saved

After a turn ends, Hermes may read the reply back and save memories, the user profile or skills, and it reports what it saved with `review.summary`. The system SHALL show that report under the latest finished reply of the thread, never under a reply still being written, as a muted row with a memory icon and the changes joined by " · ". It SHALL leave out the leading glyph and the label before the first ": ", and SHALL show nothing for a report with no changes. The row is not stored in the history, so it is gone after the thread is read again.

#### Scenario: A memory is saved after the reply

- **WHEN** a reply completed and `review.summary` arrives with "💾 Self-improvement review: Memory updated · Skill 'x' patched"
- **THEN** a row under that reply reads "Memory updated · Skill 'x' patched"

#### Scenario: The next turn is already running

- **WHEN** `review.summary` arrives while the next reply of the thread is streaming
- **THEN** the row goes under the reply before it, which the review read

### Requirement: Durable queued submission ownership

Before submitting a durable entry, the app SHALL commit submission-started state. If submission never starts, it SHALL remain unsent. If the result is unknown after restart or connection interruption, it SHALL show an unknown submission outcome and SHALL NOT retry automatically or enable the ordinary unsent-entry send control. The user SHALL be able to inspect current conversation history and discard the local uncertain record. Sending the same content again SHALL require an explicit new prompt and warn that the earlier attempt may already have reached Hermes. Text matching SHALL NOT be used as proof of backend acceptance.

A successful `prompt.submit` result with status `streaming`, `queued`, `redirected`, or `steered` SHALL transfer ownership to Hermes and remove the entry from the locally unsent queue. A record whose local acceptance write was interrupted SHALL remain uncertain even if the backend may have accepted it. No backend idempotency guarantee SHALL be assumed. A durable queued dispatch SHALL append its user transcript row only after known positive status acceptance. The optional canonical user-row receipt SHALL remain a separate proof and SHALL NOT replace the status acceptance boundary.

#### Scenario: Unknown submit status

- **WHEN** the submit response has a missing, empty, malformed or unknown status
- **THEN** local ownership remains uncertain, even if a canonical user row receipt or reply completion arrives
- **AND** no automatic resend occurs

#### Scenario: Credential expiry retains local work

- **WHEN** the server rejects the refresh token
- **THEN** encrypted queued records remain stored but queue access, visible DTOs and auxiliary leases are revoked
- **AND WHEN** the same owner is verified again
- **THEN** their queue reloads paused without an automatic submission

#### Scenario: Explicit sign-out after expiry

- **WHEN** the user explicitly signs out after credentials expired
- **THEN** the remembered owner scope is deleted
- **AND** records belonging to another account remain intact

#### Scenario: Profile cannot be resolved

- **WHEN** the server cannot provide a nonempty selected or active profile
- **THEN** ordinary immediate sends keep their existing behavior
- **AND** durable enqueue and replay are refused without clearing the draft or rebinding stored records

#### Scenario: Active profile changes after resolution

- **WHEN** a default profile was resolved before durable dispatch
- **AND** the backend later selects another active profile
- **THEN** the dispatch still names its original resolved profile explicitly

#### Scenario: Lost submit answer

- **WHEN** submission starts and the app loses the connection before acceptance can be established
- **THEN** the entry is shown as uncertain and no automatic resend occurs

#### Scenario: Server queues a prompt

- **WHEN** `prompt.submit` answers with status `queued`
- **THEN** the app removes the entry from its local unsent queue and follows the existing server-turn behavior

#### Scenario: User discards uncertain entry

- **WHEN** the user discards an uncertain local entry
- **THEN** its local payload is deleted without interrupting or removing any backend turn

### Requirement: Queue recovery backend contract

Recovery SHALL use existing `session.resume` and `prompt.submit` over `/api/ws`, including `session_id`, `text`, and `queued: true` for a queued send. Existing `session.info` running state and the existing settle fallback SHALL continue to govern live queues, but SHALL NOT release restored queues. Existing conversation-history reads SHALL remain informational for uncertain submissions. The contract baseline is bundled Hermes revision `167e9fdb84248cd0fff80762dc57b6a914b6e930`. No new API, RPC field, or minimum Hermes version SHALL be required.

#### Scenario: Backend lacks queue recovery extension

- **WHEN** the existing supported gateway provides its current session and submit contracts
- **THEN** reviewed queue recovery works without an additional backend capability

### Requirement: Model and effort pill in the composer

The system SHALL show a pill in the composer with the open chat's model id and, when that model reasons and an effort is chosen, the effort's label after a separator in a dimmer colour. With no choice made in the chat, the pill SHALL show the profile's current model as reported by the server. A long model id SHALL be truncated with an ellipsis so the pill stays on one line. The pill SHALL be hidden while the model list has not loaded, when loading it failed, and when no provider is ready.

#### Scenario: Default model shown

- **WHEN** a chat is open, no model has been chosen in it, and the options report `"model": "claude-opus-4"`
- **THEN** the pill reads "claude-opus-4"

#### Scenario: Choice with effort shown

- **WHEN** the user has chosen model `gpt-5` with effort `high` in the open chat
- **THEN** the pill reads "gpt-5 · High", with "High" in a dimmer colour

#### Scenario: Options unavailable

- **WHEN** `GET /api/model/options` fails or lists no authenticated provider with models
- **THEN** no pill is shown and the composer works as before

### Requirement: Picking a model and effort

The system SHALL open a picker when the pill is tapped, as a bottom sheet below 900 logical pixels and as a dialog at 900 or wider. The picker SHALL list the models of every authenticated provider that has models, grouped under the provider's name, with the chat's current model checked. When the selected model reasons, the picker SHALL offer the effort levels Minimal, Low, Medium, High, Extra High, Max and Ultra, and Off when the model can disable reasoning. When it does not reason, no effort SHALL be offered and none SHALL be sent. Picking a model or an effort SHALL update the pill at once. Switching to another profile SHALL reload the list and drop the choice.

#### Scenario: Pick a model

- **WHEN** the user taps the pill and picks `gpt-5` under OpenAI
- **THEN** the pill shows "gpt-5" and the next message in that chat uses it

#### Scenario: Model without reasoning

- **WHEN** the selected model's capabilities report `"reasoning": false`
- **THEN** the picker offers no effort levels and the pill shows only the model

#### Scenario: Profile switch

- **WHEN** the user switches the chat screen to another profile
- **THEN** that profile's model list is loaded and the pill shows its current model

### Requirement: Sending the chosen model

The system SHALL send a chat's model choice to the gateway with the message. For a new chat, `session.create` SHALL carry `model`, `provider` and, when an effort is chosen, `reasoning_effort`. For an existing chat, after `session.resume` and before `prompt.submit`, the system SHALL call `config.set` with the runtime `session_id`, key `model` and value `<model> --provider <provider> --session` when the model differs from the one last applied to that chat, and with key `reasoning` and the effort as value when the effort differs. It SHALL NOT send `scope: "global"`. With no choice made, none of these fields or calls SHALL be sent. An error from `session.create` or `config.set` SHALL end the send as a failed reply, as any other gateway error does.

#### Scenario: New chat with a choice

- **WHEN** the user picks `gpt-5` from provider `openai` with effort `high` and sends the first message of a new chat
- **THEN** `session.create` carries `"model": "gpt-5"`, `"provider": "openai"` and `"reasoning_effort": "high"`

#### Scenario: Existing chat, model changed

- **WHEN** the user picks a different model in an existing chat and sends a message
- **THEN** `config.set` with key `model` goes out before `prompt.submit`

#### Scenario: Existing chat, nothing changed

- **WHEN** the user sends a second message in a chat without changing the choice
- **THEN** no `config.set` is sent

### Requirement: Model options contract

The system SHALL load the model list with `GET /api/model/options`, with the `profile` query parameter when a profile is known. The answer is an object with `providers`, `model` (the current model id) and `provider` (the current provider slug). Each provider carries `slug`, `name`, `is_current`, `authenticated` (may be missing), `models` (a list of model id strings) and `capabilities` (a map from model id to an object with `reasoning` and optionally `can_disable_reasoning`). A missing `reasoning` SHALL be read as true. A provider SHALL be listed only when `authenticated` is not false and it has models. The body SHALL be parsed leniently: rows without a `slug` and model entries that are not strings are skipped, and a body that is not an object reads as no providers. The session overrides rely on `session.create` accepting `model`, `provider` and `reasoning_effort`, and on `config.set` accepting the session-scoped `model` and `reasoning` keys. The minimum Hermes version is 0.21.4.

#### Scenario: Junk rows skipped

- **WHEN** the options list a provider without a `slug` and a provider whose `models` holds a number
- **THEN** the first is left out and the second lists only its string model ids

#### Scenario: Unauthenticated provider hidden

- **WHEN** a provider row has `"authenticated": false`
- **THEN** its models are not offered

### Requirement: Composer layout

The system SHALL show the composer as one rounded card with the text field on top and a row below it holding, from left to right, an attach button, the model pill when it is shown, a flexible gap and a send button. The send button SHALL be a filled circle in the primary colour with an upward arrow, and SHALL look disabled and do nothing while the field is blank and there are no attachments. The text field SHALL grow with its text up to eight lines and then scroll. The stop bar, the queued messages and the attachment chips SHALL be shown above the card. The card SHALL stay above the bottom safe area and the on-screen keyboard. The layout uses no backend route or RPC method.

#### Scenario: Empty composer

- **WHEN** the chat is open with nothing typed and nothing attached
- **THEN** the card shows the hint "Message Hermes…", and its bottom row shows the attach button, the pill and a disabled send button, in that order

#### Scenario: Text makes the message sendable

- **WHEN** the user types "hello"
- **THEN** the send button turns primary and tapping it sends "hello"

#### Scenario: Attachments alone are sendable

- **WHEN** the field is blank and a file is attached
- **THEN** the send button is enabled and the file's chip is shown above the card

#### Scenario: Reply in flight

- **WHEN** a reply is being written and a message is queued
- **THEN** the stop bar and the queued message are shown above the card and the hint reads "Queue a message…"

#### Scenario: No pill

- **WHEN** the model list is not available
- **THEN** the bottom row holds only the attach and send buttons

#### Scenario: Attach

- **WHEN** the user taps the attach button
- **THEN** the same attachment menu opens as before

### Requirement: Renewable session transport boundary

A renewable chat transport SHALL preserve its public identity while replacing a closed delegate. Suspension SHALL synchronously reject new protected operations, invalidate pending operation results, and cancel active stream subscriptions before closing the old delegate. Only explicit renewal SHALL create a fresh delegate. Permanent retirement SHALL prevent renewal. The proxy SHALL preserve acknowledgement of its latest submitted prompt through suspension and renewal, including acceptance learned during cancellation, until a new send begins. This boundary SHALL NOT independently authorize account recovery or undo already dispatched server effects.

#### Scenario: A request finishes after suspension
- **WHEN** a delegate request completes after its operation epoch has been suspended
- **THEN** the proxy rejects its result as suspended instead of publishing stale success or failure

#### Scenario: A stream is subscribed after suspension
- **WHEN** a stream created before suspension is first listened to afterward
- **THEN** no delegate stream is subscribed and the listener receives a suspended result

#### Scenario: Active streams are suspended
- **WHEN** suspension occurs with active reply or follow-up subscriptions
- **THEN** those subscriptions are cancelled before the old delegate closes and no later event is relayed

#### Scenario: Renewal overlaps old cleanup
- **WHEN** renewal creates a fresh delegate before old asynchronous cleanup finishes
- **THEN** old cleanup cannot clear or close the fresh delegate

#### Scenario: Permanently retired transport
- **WHEN** a retired proxy is asked to renew or perform an operation
- **THEN** it rejects the operation without creating a delegate or dispatching protected work

#### Scenario: Submit is accepted during cancellation
- **WHEN** an already dispatched prompt is accepted while suspension cancels its stream
- **THEN** the proxy continues to report that acknowledgement after suspension and renewal until another send begins

### Requirement: Suspended chat activity

The system SHALL stop new protected chat loads, searches, commands, sends, retries, answers and sidebar mutations while main session activity is suspended. In-flight results and errors SHALL NOT alter retained chat state, restore a draft, start another request or post a notification after suspension, including after subsequent recovery. The current profile, selection and local chat state SHALL remain available for verified recovery.

#### Scenario: In-flight work completes during sign-in

- **WHEN** session activity suspends with a chat load, reply stream or command still pending
- **THEN** the late result or error leaves retained state and notifications unchanged
- **AND** streams and timers stop and attempts to send or navigate issue no protected request

#### Scenario: An earlier listener invokes protected work during pause

- **WHEN** an earlier activity listener invokes a send or sidebar mutation while the signal already contains false
- **THEN** the controller and its sidebar helpers reject the action before their own activity listener runs

#### Scenario: Activity resumes reentrantly during pause delivery

- **WHEN** an earlier listener resumes activity before the controller observes the intermediate false value
- **THEN** the delivered activity notifications still invalidate old commands, reply streams, timers, and queued continuations

#### Scenario: A state notification or callback suspends activity

- **WHEN** a state notification or external callback suspends activity during command publication, reply publication, sending, sidebar mutation, or an opening
- **THEN** that operation cannot continue with a protected request, expanded prompt, prefill, private announcement, or automatic opening even if activity resumes before the callback returns

#### Scenario: Undo publication suspends activity

- **WHEN** a listener suspends and resumes activity while retry or edit publishes its undo state
- **THEN** the retired operation does not dispatch an undo or restore a composer draft
- **AND** the original transcript remains available

### Requirement: Chat reconciliation after recovery

After verified same-account activity resumes, the system SHALL reload server-owned chat state and preserve the selected profile and thread when they remain valid. It SHALL NOT automatically resend a submitted or queued prompt.

#### Scenario: Recover the selected conversation

- **WHEN** activity resumes and the previously selected profile and thread still exist
- **THEN** the refreshed transcript is selected on that profile without another prompt submission

#### Scenario: Recover queues outside the first page

- **WHEN** activity resumes with queued prompts in conversations outside the first session page
- **THEN** every queue is remapped to its recovered conversation without submitting a prompt
- **AND** a missing or unreadable target retains its queued prompts in a paused, unbound local draft
- **AND** an explicit send from that draft creates a new session instead of submitting to the unavailable stored session ID

#### Scenario: The previous profile is no longer available

- **WHEN** recovery switches away from a profile that no longer exists
- **THEN** queued prompts from that profile remain in local drafts
- **AND** a session with the same ID on the replacement profile does not inherit those prompts

#### Scenario: A local reply lost its stream before a server binding

- **WHEN** activity resumes with queued prompts in an unbound local conversation whose old reply stream was suspended
- **THEN** the old pending reply no longer blocks explicit queue submission
- **AND** its local thread, settled messages, and queued prompts remain available without automatic submission
- **AND** explicit queue submission creates a new session

#### Scenario: A fresh local send begins during reconciliation

- **WHEN** an authorized explicit send begins after resume while reconciliation is still pending
- **THEN** reconciliation preserves that fresh send and its pending reply

#### Scenario: A local queue or conversation is created during reconciliation

- **WHEN** an authorized user creates a local conversation or queues a prompt while resumed reconciliation waits
- **THEN** publication preserves the latest local conversation, selection, and queued text
- **AND** no prompt is submitted automatically and no queue is rebound to another profile's stored session

### Requirement: Interrupted external opening recovery

The system SHALL retain the target, prompt, and fetch permission of an external opening interrupted by suspension. Recovery SHALL NOT automatically apply that opening or mutate its composer. The active session owner MAY take the interrupted metadata once and requeue it after dismissal and arbitration with newer intents. A newer explicit opening SHALL supersede the retained opening.

#### Scenario: Opening was held behind a session load

- **WHEN** suspension interrupts an external opening held behind a session load
- **THEN** recovery leaves its target and draft unapplied
- **AND** the active owner can take its target, prompt, and `fetchMissing` flag once
- **AND** an inactive attempt to take it leaves the metadata retained

#### Scenario: The interrupted HTTP request remains pending

- **WHEN** recovery completes before the HTTP request of an interrupted opening
- **THEN** a fresh request to create a new chat does not wait for the retired HTTP request

#### Scenario: Publishing a fetched target suspends activity

- **WHEN** a listener suspends and resumes activity while an external opening publishes its fetched thread
- **THEN** the retired opening does not select that target or fetch its messages
- **AND** its target, prompt, and fetch permission remain available for explicit owner recovery

### Requirement: Existing recovery backend contracts

Recovery SHALL use existing profile and session REST routes and existing chat RPC methods without changing backend compatibility.

#### Scenario: Backend compatibility

- **WHEN** suspended activity resumes
- **THEN** reconciliation uses existing profile and session REST routes with their existing `profiles`, `sessions` and `messages` response envelopes and existing chat RPC methods
- **AND** no endpoint, RPC or minimum supported Hermes version changes

### Requirement: Opening Memory from the background review

The "Memory & review" card of the Activity panel lists what the latest background review saved. When the chat's profile is known and the chat has a dashboard connection, that section SHALL end with a "Memory" link that opens the Memory screen for that profile. The earlier "row under the reply" no longer exists: review notes live in the Activity panel.

#### Scenario: Opening memory from the review

- **WHEN** the user taps "Memory" under the review notes of a chat in profile "work"
- **THEN** the Memory screen opens on "work"
