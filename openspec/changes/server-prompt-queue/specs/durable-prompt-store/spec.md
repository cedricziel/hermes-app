# Spec Delta

## Purpose

Removes the durable local prompt store, whose only content was a queue of prompts the app now submits to the gateway instead of holding on the device.

## REMOVED Requirements

### Requirement: Durable queue records

**Reason**: No local queue exists to record. A prompt is held by the gateway's admission FIFO as soon as it is accepted, and nothing is written to local storage.

**Migration**: None. A store left on disk by an earlier version is never read, its key is deleted first and its directory after it on every launch while either is still there (see the chat spec, "A local prompt store is not read").

### Requirement: Protected payload and retained attachments

**Reason**: The store is deleted, so there is no payload to encrypt and no app-owned attachment copy to retain. Attachments of a draft stay in the composer as they are today.

**Migration**: None. The stored attachment copies are sealed inside the old store directory, so the wipe deletes them with it and nothing re-reads them.

### Requirement: Crash-safe submission state

**Reason**: Submission is crash-safe through the gateway: `submission_id` and `input_id` on the admission, and the `input_id` match in the session snapshot after a lost answer. A local submission-started state and its claim are no longer needed.

**Migration**: None. A record left in submission-started state is ignored and is not retried.

### Requirement: Unavailable storage and deletion

**Reason**: The app no longer reads or writes a local prompt store, so locked, unavailable or corrupt storage cannot affect the queue. The store's own cleanup on sign-out, server removal and conversation deletion has nothing left to clean: one silent wipe of the old directory and key replaces it, and no account-scoped cleanup runs again.

**Migration**: Until that wipe, an earlier version's encrypted prompt text and attachment copies stay at rest, unread and unreachable from the app; the wipe deletes them, and nothing is drained or reported.

### Requirement: Backend independence

**Reason**: The queue now depends on the gateway's admission methods and the session snapshot's `pending` list, which the pinned contract carries; a gateway without them refuses the send as a version mismatch and shows no queue.

**Migration**: None.
