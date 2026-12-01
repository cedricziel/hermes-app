# Proposal

## Why

The composer keeps a draft per profile and chat in memory only. Leaving a chat for another one keeps it for the session, but closing the app loses every unsent draft: someone who types a long prompt, is interrupted, and comes back finds an empty composer. The durable queue already proves the device can hold protected chat text across launches; the draft should survive the same way.

## What Changes

- The composer's text is saved as a draft for the chat it was typed in, and read back when that chat opens again, including after the app is relaunched.
- A draft is stored per server, account, profile and chat id, encrypted at rest, under the same protection model as the durable queue: an AES-256-GCM key per account in secure storage, a protected application-support directory, and one serialized write chain.
- A draft is written on change after a short debounce, and immediately when the app goes to the background (`paused` or `hidden`) or the chat is left.
- A draft holds text only, at most 20,000 characters. At most 50 chats keep a draft per account; the oldest write is evicted. Attachment drafts are not stored.
- A stored draft is cleared when the chat's prompt is accepted (the composer is cleared locally on send), when the chat is deleted, on explicit sign-out, and on a change of server or account — each after any in-flight write has settled. A session expiry keeps the draft, scoped to the owner it was typed under.
- Restoring never overwrites text the user already typed, never puts a draft into another chat, and never sends or queues anything. A restored draft sets text only; its selection is at the end and it is not focused.
- App Lock covers the composer, and no lock-exempt surface reads drafts: the store is read only while the app is unlocked and the connection is ready, and conversation windows and the quick panel receive no draft persistence.
- A corrupt, partial or undecryptable row reads as no draft and is never a crash. A failed write is reported (a `chat.draft.storage_failed` log event, and a crash-reporter entry for a programming error) and leaves the composer unaffected; the text stays in the field.
- No new UI and no user-visible strings.

Non-goals:

- Attachment drafts (files) across launches. They stay in memory for the session, and `chat-attachments` behaviour is unchanged.
- Drafts for a chat Hermes has not stored yet (an unsent "New chat"): its id is minted per launch, so there is nothing to restore it into. Such a draft still survives leaving the chat within the session.
- Drafts in conversation windows and the quick panel (they run without App Lock and without the queue's protected storage).
- Syncing drafts between devices, a draft list, or a "draft restored" notice.
- Changing how a prompt is sent, queued, retried or edited.

## Capabilities

### New Capabilities

- `chat-drafts`: what a composer draft is, where it is scoped, how it is stored and protected, when it is written, restored and cleared, and what it never does.

### Modified Capabilities

None: the composer's send, queue, attachment and App Lock behaviour keep the requirements they have; this adds a store behind the same composer.

## Impact

- Code: new `lib/src/chat/drafts/` (`draft_scope.dart`, `draft_store.dart`, `draft_keys.dart`, `durable_draft_store.dart`, `draft_autosave.dart`, `draft_persistence.dart`), a new screen part `lib/src/chat/chat_screen_drafts.dart`, small hooks in `lib/src/chat/chat_screen.dart`, `lib/src/chat/chat_screen_composer.dart`, `lib/src/chat/chat_screen_recipients.dart`, `lib/src/chat/chat_controller.dart` and `lib/src/chat/chat_controller_queues.dart` (the delete cleanup), `lib/src/app/providers/app_lock_providers.dart`, and tests under `test/chat/drafts/`.
- Backend: none. No route or RPC is called; drafts never leave the device.
- Platform: no entitlement, manifest or Xcode change. The store lives under the queue's protected directory (`DurableQueues`), which the existing iOS, Android and macOS channels already create with protected permissions; Linux and Windows use the same application-support path with owner-only permissions.
- Security and privacy: draft text is user content. It is encrypted with AES-256-GCM before it touches disk, under a per-account key kept in secure storage with the queue's accessibility settings (`unlocked_this_device`, no backup), and the ciphertext's additional data binds the exact scope, so a row moved to another chat or account fails to decrypt. The file holds no profile name, server address, account name or chat id: every level of the path and the additional data is a digest. Sign-out, a server or account change and a deleted chat remove the rows; App Lock keeps the text out of the composer and out of every surface that is shown while locked. No draft text reaches a breadcrumb, span, log event, notification or the surface snapshot.
- Observability: a `chat.draft.storage_failed` log event (`operation` load | write | delete | cleanup, `reason` a fixed word, `error.type`) so a broken store is countable without carrying text; a crash-reporter entry for a programming error through `reportChatBug`. No breadcrumb (the composer's text is not a step worth a trail) and no span (local file I/O, already covered by the queue's own storage span pattern).
