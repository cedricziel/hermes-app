/// How the chat UI sends a message and receives the streamed reply,
/// independent of the wire protocol. The Hermes dashboard implements it over
/// its `/api/ws` JSON-RPC socket (`prompt.submit` → `message.delta` ...).
library;

import 'dart:async';
import 'dart:typed_data';

import '../models/model_provider_option.dart';
import '../workspaces/workspace_models.dart';
import 'chat_models.dart';
import 'prompt_admission.dart';
import 'chat_warning_state.dart';
import 'chat_session_state.dart';
import 'slash_command.dart';
import 'todo_plan/todo_plan_state.dart';
import 'moa_progress_state.dart';
import 'session_usage/usage_snapshot.dart';
import 'side_results/side_result_state.dart';
import 'connector_operation_state.dart';
import 'billing_verification_controller.dart';
import 'process_output_state.dart';
import 'reactions/reaction_state.dart';
import 'tool_progress.dart';

sealed class ChatEvent {
  const ChatEvent();
}

final class MoaUpdated extends ChatEvent {
  const MoaUpdated(
    this.update, {
    required this.runtimeId,
    required this.connection,
    required this.identity,
  });
  final MoaUpdate update;
  final String runtimeId;
  final Object? connection;
  final Object identity;
}

final class TodoUpdated extends ChatEvent {
  const TodoUpdated(
    this.snapshot, {
    required this.runtimeId,
    required this.connection,
  });
  final TodoSnapshot snapshot;
  final String runtimeId;
  final Object? connection;
}

final class SessionControlUpdated extends ChatEvent {
  const SessionControlUpdated(this.control, {required this.runtimeId});
  final SessionControlSnapshot control;
  final String runtimeId;
}

final class SessionControlUnavailable extends ChatEvent {
  const SessionControlUnavailable(this.runtimeId);
  final String runtimeId;
}

final class SessionWaitUpdated extends ChatEvent {
  const SessionWaitUpdated(this.kind, this.text, {required this.runtimeId});
  final String kind;
  final String text;
  final String runtimeId;
}

final class SessionReclaimed extends ChatEvent {
  const SessionReclaimed(this.runtimeId, this.storedSessionId, this.reason);
  final String runtimeId;
  final String storedSessionId;
  final String reason;
}

final class SessionResumeProgress extends ChatEvent {
  const SessionResumeProgress(this.progress, {required this.runtimeId});
  final ResumeProgress progress;
  final String runtimeId;
}

final class SessionUsageUpdated extends ChatEvent {
  const SessionUsageUpdated(
    this.snapshot, {
    required this.runtimeId,
    this.connection,
    this.finalSnapshot = false,
    this.malformed = false,
  });
  final UsageSnapshot? snapshot;
  final String runtimeId;
  final Object? connection;
  final bool finalSnapshot, malformed;
}

final class ConnectorOperationReceived extends ChatEvent {
  const ConnectorOperationReceived(
    this.operation, {
    required this.runtimeId,
    required this.connection,
  });
  final ConnectorOperationSnapshot operation;
  final String runtimeId;
  final Object? connection;
}

final class BillingVerificationReceived extends ChatEvent {
  const BillingVerificationReceived(
    this.details, {
    required this.runtimeId,
    required this.connection,
  });
  final BillingVerificationDetails details;
  final String runtimeId;
  final Object? connection;
}

final class SideResultReceived extends ChatEvent {
  const SideResultReceived(
    this.result, {
    required this.runtimeId,
    required this.connection,
  });
  final SideResult result;
  final String runtimeId;
  final Object? connection;
}

final class ProcessOutputReceived extends ChatEvent {
  const ProcessOutputReceived(
    this.update, {
    required this.runtimeId,
    required this.connection,
  });
  final ProcessOutputUpdate update;
  final String runtimeId;
  final Object? connection;
}

final class MessageReactionsUpdated extends ChatEvent {
  const MessageReactionsUpdated(
    this.snapshot, {
    required this.runtimeId,
    required this.connection,
  });
  final MessageReactionSnapshot snapshot;
  final String runtimeId;
  final Object? connection;
}

final class SessionAcknowledgementReported extends ChatEvent {
  const SessionAcknowledgementReported(
    this.acknowledgement, {
    required this.runtimeId,
    required this.connection,
  });
  final SessionAcknowledgement acknowledgement;
  final String runtimeId;
  final Object? connection;
}

/// First event when [ChatTransport.send] starts a new thread: the id the
/// dashboard stored it under, the same id `GET /api/sessions` lists.
final class ThreadBound extends ChatEvent {
  const ThreadBound(this.threadId);

  final String threadId;
}

/// Where Hermes started the session [ThreadBound] named: `info.cwd`,
/// `info.branch` and `info.project` of `session.create`. Only a new chat
/// reports it. Paths stay in memory; nothing here is logged.
final class WorkspaceBound extends ChatEvent {
  const WorkspaceBound({
    required this.cwd,
    this.branch,
    this.project,
    this.gitRepoRoot,
    this.retriedWithoutExplicit = false,
  });

  final String cwd;

  /// `info.git_repo_root` when the server reports it.
  final String? gitRepoRoot;
  final String? branch;
  final WorkspaceProjectRef? project;

  /// Whether the create was sent again without `cwd_explicit` because the
  /// server did not know the flag, so a named profile may have kept its own
  /// folder.
  final bool retriedWithoutExplicit;
}

/// Acceptance of the submitted prompt, without proof of its final answer.
final class PromptAcknowledged extends ChatEvent {
  const PromptAcknowledged(this.userRowId, {this.runtimeId, this.connection});
  final int userRowId;
  final String? runtimeId;
  final Object? connection;
}

/// The gateway's receipt for the prompt the latest [ChatTransport.send] wrote:
/// its admission in the session's FIFO, when the answer carried one. The app
/// reads the queue from the session snapshot; this is the receipt of its own
/// send, which is the only admission it can match by `input_id`.
final class PromptAdmissionReceived extends ChatEvent {
  const PromptAdmissionReceived(this.admission);

  final PromptAdmission admission;
}

final class PromptAccepted extends ChatEvent {
  const PromptAccepted(this.status);
  static const allowedStatuses = {
    'streaming',
    'queued',
    'redirected',
    'steered',
  };

  /// The made-up status of an answer with none: Hermes ended a spoken or typed
  /// stop phrase itself (`voice_stopped`, no `status`), so no turn runs and
  /// the prompt has no reply. Not one of [allowedStatuses].
  static const voiceStopped = 'voice_stopped';
  final String status;
}

/// A send that asked for [ChatTransport.send]'s `authorize` was withdrawn
/// before `prompt.submit` was written: nothing reached the server.
final class PromptNotSent implements Exception {
  const PromptNotSent();
  @override
  String toString() => 'The prompt was withdrawn before it was sent.';
}

final class QueueSubmissionNotStarted implements Exception {
  const QueueSubmissionNotStarted(this.cause);
  final Object cause;
  @override
  String toString() => 'Queued prompt was not submitted.';
}

/// How far a [ChatTransport.send] got when it failed.
enum SendStep {
  /// No connection yet.
  connect,

  /// Connected; opening or resuming the session.
  open,

  /// Session open; attaching files. Nothing was submitted.
  attach,

  /// `prompt.submit` was written without an answer. Includes a rejection of
  /// it, since the server may have recorded the prompt.
  submit,

  /// `prompt.submit` was answered; the reply broke afterwards.
  reply,
}

/// The error of a send that was asked to report its step (one given an
/// `onSubmitting`). It holds the original error in [cause] and names the
/// [step], and nothing of the prompt or the server's wording.
final class SendFailure implements Exception {
  const SendFailure(this.step, this.cause);
  final SendStep step;
  final Object cause;

  /// Whether the prompt was certainly not written to the server.
  bool get beforeSubmit => step.index < SendStep.submit.index;

  @override
  String toString() => 'Send failed at ${step.name}.';
}

final class ReplyStarted extends ChatEvent {
  const ReplyStarted();
}

/// A chunk of reply text to append to what has streamed so far.
final class ReplyDelta extends ChatEvent {
  const ReplyDelta(this.text);

  final String text;
}

/// The model's reasoning: [text] is appended to what has streamed so far.
/// A [fallback] is only a preview Hermes sends after the model answered (its
/// `reasoning.available`, the start of the reply text), for providers that
/// stream nothing: it is shown only when no reasoning or text streamed.
final class ReasoningUpdated extends ChatEvent {
  const ReasoningUpdated(this.text, {this.fallback = false});

  final String text;
  final bool fallback;
}

/// A checkpoint Hermes reached before its answer is done: text it wrote
/// beside a tool call, or before continuing on. [text] is the final form of
/// that segment and replaces whatever streamed for it, which may be only a
/// prefix of it or hold markup Hermes strips.
final class ReplyCheckpoint extends ChatEvent {
  const ReplyCheckpoint(this.text, {this.alreadyStreamed = true});

  final String text;

  /// False when [text] was never streamed, so it must be added to the reply
  /// rather than taken as the final form of text already on screen.
  final bool alreadyStreamed;
}

/// The reply failed with [message] but the server has not sent its final
/// completion yet. Held until the turn settles, so a failure that a later
/// completion explains is not shown twice.
final class ReplyErrored extends ChatEvent {
  const ReplyErrored(this.message);

  final String message;
}

/// The session's state as the server reports it. [running] false is the
/// settle signal: the turn is over even if no completion arrived. A changed
/// [storedSessionId] re-keys the thread whatever [running] says, since
/// compressing the conversation can rotate the id mid-turn.
final class SessionInfo extends ChatEvent {
  const SessionInfo({
    this.running,
    this.storedSessionId,
    this.usage,
    this.usageRuntimeId = '',
    this.usageConnection,
  });

  /// Null when the server did not say.
  final bool? running;
  final String? storedSessionId;

  /// The session's usage, which Hermes reports after each turn and after a
  /// compress, for the runtime [usageRuntimeId] on [usageConnection]. Null
  /// when the frame carried none or it did not decode.
  final UsageSnapshot? usage;
  final String usageRuntimeId;
  final Object? usageConnection;
}

/// Hermes compacted the conversation on its own (`status.update` of kind
/// `compacted`) in the runtime [runtimeId]: the usage, and the context
/// breakdown while it is open, are read again. It is never progress, an
/// answer, the opening of a reply or a request.
final class ContextCompacted extends ChatEvent {
  const ContextCompacted({required this.runtimeId});
  final String runtimeId;
}

/// What the agent is doing while it writes, shown in place of the generic
/// "Thinking…" label. Empty [text] clears it.
final class ReplyStatus extends ChatEvent {
  const ReplyStatus(this.text, {this.kind});

  /// The text to show; empty with no [kind] clears the status.
  final String text;

  /// A status the widget layer words itself, so the text is localized.
  final ReplyStatusKind? kind;
}

/// A status of the turn that has no server text of its own.
enum ReplyStatusKind { compacting, compressing }

final class WarningScopeDiscarded extends ChatEvent {
  const WarningScopeDiscarded();
}

final class ToolRiskFlagged extends ChatEvent {
  const ToolRiskFlagged(this.toolId, this.risk, {this.runtimeId = ''});
  final String toolId;
  final ToolOutputRisk risk;
  final String runtimeId;
}

final class NoticeShown extends ChatEvent {
  const NoticeShown(this.notice, {this.runtimeId = ''});
  final AgentNotice notice;
  final String runtimeId;
}

final class NoticeCleared extends ChatEvent {
  const NoticeCleared(this.key, {this.runtimeId = ''});
  final String key;
  final String runtimeId;
}

/// The server withdrew input requests before they were answered, e.g. an
/// interrupt. An empty [requestIds] means every request of the reply.
final class InputRequestsCancelled extends ChatEvent {
  const InputRequestsCancelled(this.requestIds);

  final List<String> requestIds;
}

/// The server folded the prompt into the turn already running, so no reply of
/// its own will come. The placeholder for it is removed, not shown as failed.
final class PromptFolded extends ChatEvent {
  const PromptFolded();
}

/// A frame of a turn Hermes ran on its own ahead of the prompt just sent, as
/// after a resume that reported `auto_continue`. [ChatTransport.send] hands it
/// over as it arrives and the controller shows it in a reply of its own, in
/// front of the prompt's, which keeps waiting for its turn.
///
/// [event] is what the frame means: a delta, a tool call, an approval, the
/// turn's completion or the idle report that trails it.
final class UnsolicitedEvent extends ChatEvent {
  const UnsolicitedEvent(this.event);

  final ChatEvent event;
}

/// The reply text as the server now holds it. It replaces what streamed since
/// the last seal, because the streamed deltas were lost or are out of date.
///
/// [continued]: the server was restarted and re-runs the turn this reply
/// showed, so what the reply had is the interrupted attempt's: its calls that
/// never reported an end ended with the process, and the text that streams now
/// is the re-run's.
final class ReplyRebuilt extends ChatEvent {
  const ReplyRebuilt(this.text, {this.continued = false});

  final String text;
  final bool continued;
}

/// The thread's history changed in a way the stream cannot carry, so the
/// controller should read it again over REST once no reply is pending.
final class ThreadNeedsRefetch extends ChatEvent {
  const ThreadNeedsRefetch();
}

/// The model began writing a call to [name]; its arguments are still coming.
final class ToolPreparing extends ChatEvent {
  const ToolPreparing(this.name);

  final String name;
}

final class ToolStarted extends ChatEvent {
  const ToolStarted({
    required this.name,
    this.summary = '',
    this.id = '',
    this.args,
    this.runtimeId = '',
    this.labels = const [],
  });

  /// Hermes' id for the call; empty when it sent none.
  final String id;
  final String name;
  final String summary;
  final Map<String, Object?>? args;
  final String runtimeId;
  final List<ToolLabel> labels;
}

final class ToolFinished extends ChatEvent {
  const ToolFinished({
    required this.name,
    this.id = '',
    this.failed = false,
    this.warning = false,
    this.interrupted = false,
    this.result = '',
    this.resultData,
    this.diff = '',
    this.duration,
    this.labels = const [],
  });

  /// The id of the call this finishes; empty when Hermes sent none, and the
  /// call is then told by [name].
  final String id;
  final String name;
  final bool failed;

  /// The call did not fail but did not do its work, as a memory that is
  /// full.
  final bool warning;

  /// The run was killed before it finished, as by stopping the reply.
  final bool interrupted;

  final String result;

  /// The result as Hermes sent it, a decoded JSON value.
  final Object? resultData;

  /// A unified diff of the file the call changed, for edits.
  final String diff;

  /// How long the call ran, when Hermes timed it.
  final Duration? duration;
  final List<ToolLabel> labels;
}

/// A running tool call reported its own progress (`tool.progress`): an MCP
/// server's `notifications/progress`, relayed by Hermes at most once per
/// 500 ms per call.
///
/// It never changes a reply: the controller writes it to the chat's
/// [ToolProgressStore] and the running call's card draws it there.
final class ToolProgressUpdated extends ChatEvent {
  const ToolProgressUpdated({
    required this.toolId,
    required this.progress,
    this.runtimeId = '',
  });

  /// Hermes' id for the call, the same one `tool.start` gave it.
  final String toolId;

  /// The server's own report, as the card shows it (see [ToolProgress]).
  final ToolProgress progress;

  final String runtimeId;

  @override
  String toString() => 'ToolProgressUpdated';
}

/// The dashboard named (or renamed) the thread.
final class ThreadTitled extends ChatEvent {
  const ThreadTitled(this.title);

  final String title;
}

/// Hermes' background review of the last reply saved something: memories,
/// the user profile or skills. It runs after the turn has ended.
final class ReviewSummarized extends ChatEvent {
  const ReviewSummarized(this.items);

  /// One entry per change, such as "Memory updated".
  final List<String> items;
}

/// The agent is waiting for the user's consent to run something.
final class ApprovalRequested extends ChatEvent {
  const ApprovalRequested(this.request, {this.raisedAsEvent = false});

  final ApprovalRequest request;

  /// The server raised it as an `approval.request` event rather than as a
  /// request to the client, so `request.answer` cannot resolve it.
  final bool raisedAsEvent;
}

/// The agent is waiting for the user to answer one or more questions.
final class ClarifyRequested extends ChatEvent {
  const ClarifyRequested(this.request, {this.raisedAsEvent = false});

  final ClarifyRequest request;

  /// The server raised it as a `clarify.request` event rather than as a
  /// request to the client, so `request.answer` cannot resolve it.
  final bool raisedAsEvent;
}

/// The agent waits on a masked vault prompt this app renders itself.
final class VaultRequested extends ChatEvent {
  const VaultRequested(this.request);

  final VaultRequest request;
}

/// The agent is waiting on something this app cannot ask for, so the user has
/// to answer it elsewhere.
final class UnsupportedRequested extends ChatEvent {
  const UnsupportedRequested(this.request);

  final UnsupportedRequest request;
}

/// The gateway gave up waiting on request [requestId].
final class InputRequestExpired extends ChatEvent {
  const InputRequestExpired(this.requestId);

  final String requestId;
}

/// A `subagent.*` frame the gateway relayed on the reply's session: one
/// delegated child upserted by its [subagent] id. The gateway sends
/// `subagent.spawn_requested` / `subagent.start` when a child begins,
/// `subagent.progress` / `subagent.tool` / `subagent.thinking` while it
/// works, and `subagent.complete` when it ends.
final class SubagentUpdated extends ChatEvent {
  const SubagentUpdated(this.subagent);

  final Subagent subagent;
}

/// Last event of a reply. [text] is the full final text; [failed] is true when
/// the turn ended in an error and [text] carries the message.
final class ReplyCompleted extends ChatEvent {
  const ReplyCompleted(
    this.text, {
    this.failed = false,
    this.stopped = false,
    this.previewed = false,
    this.reused = false,
    this.transformed = false,
    this.partial = false,
    this.error,
    this.reasoning = '',
    this.usage,
    this.usageMalformed = false,
    this.usageRuntimeId = '',
    this.usageConnection,
  });

  final UsageSnapshot? usage;
  final bool usageMalformed;
  final String usageRuntimeId;
  final Object? usageConnection;
  final String text;
  final bool failed;

  /// The user stopped the reply, so [text] may be short or empty.
  final bool stopped;

  /// [text] is what the server already previewed to the user, so it is not
  /// new text to show again.
  final bool previewed;

  /// [text] is what streamed, sent again as the final answer.
  final bool reused;

  /// [text] is the final form of what streamed, which may differ from it.
  final bool transformed;

  /// The reply failed after some of its text was written; [text] keeps it.
  final bool partial;

  /// Why the reply failed, when it did.
  final String? error;

  /// The turn's latest reasoning, which Hermes sends with the completion
  /// whatever its `display.show_reasoning` says and whether or not it
  /// streamed. Empty when the model shared none.
  final String reasoning;
}

/// Whether [event] shows that a turn is under way, as opposed to a report
/// about the session. The transport takes it for "the turn has begun", and the
/// controller opens a reply for a turn it did not submit.
bool beginsTurn(ChatEvent event) => switch (event) {
  ReplyStarted() ||
  ReplyDelta() ||
  ReasoningUpdated() ||
  ToolPreparing() ||
  ToolStarted() ||
  ToolFinished() ||
  ReplyErrored() => true,
  _ => false,
};

/// Whether [event] opens a turn nobody asked for, as on the follow-ups. A
/// failure or a finished tool call alone is a stray tail of a turn that already
/// ended, so they do not open one; [beginsTurn] counts them for a prompt the
/// app sent itself.
bool opensTurn(ChatEvent event) =>
    beginsTurn(event) && event is! ReplyErrored && event is! ToolFinished;

/// The profile a message was sent under no longer exists on the dashboard, so
/// no session could be created or resumed in it. Sending again fails the same
/// way until another profile is picked.
class ProfileUnavailableException implements Exception {
  const ProfileUnavailableException();

  @override
  String toString() => 'The selected profile is no longer available';
}

/// The most a single attachment may weigh: what Hermes accepts for an image,
/// applied to every file.
const kMaxAttachmentBytes = 25 * 1024 * 1024;

const kAttachmentsUnsupportedMessage =
    "This Hermes server can't receive attachments. "
    'Update Hermes to attach files.';

const kAttachmentUnreadable = 'the file could not be read.';

String attachmentTooLargeMessage(String name) =>
    "$name is larger than ${kMaxAttachmentBytes ~/ (1024 * 1024)} MB "
    "and can't be sent.";

String attachmentFailedMessage(String name, String reason) =>
    'Could not attach $name: $reason';

/// A file to send with a message. Its content is read only when the message
/// goes out.
class OutgoingAttachment {
  const OutgoingAttachment({
    required this.name,
    required this.kind,
    required this.read,
    this.mimeType,
  });

  final String name;
  final AttachmentKind kind;
  final String? mimeType;

  /// Reads the whole file.
  final Future<Uint8List> Function() read;
}

/// An attachment could not be sent, so the message was not either. [message]
/// is fit to show the user.
class AttachmentException implements Exception {
  const AttachmentException(this.message);

  final String message;

  @override
  String toString() => 'AttachmentException: $message';
}

/// An answer to a request given outside the chat, as from a notification.
sealed class OpenRequestAnswer {
  const OpenRequestAnswer();
}

/// One of the choices an approval offered: `once`, `session`, `always` or
/// `deny`.
final class ApprovalChoiceAnswer extends OpenRequestAnswer {
  const ApprovalChoiceAnswer(this.choice);

  final String choice;
}

/// The answer to the one question of a clarify request.
final class QuestionAnswer extends OpenRequestAnswer {
  const QuestionAnswer({
    required this.questionId,
    required this.values,
    this.multiSelect = false,
  });

  final String questionId;
  final List<String> values;
  final bool multiSelect;
}

/// The chat a [ChatTransport.branchThread] made, by its stored id.
class BranchedThread {
  const BranchedThread(this.id, {this.parent});

  final String id;

  /// The stored id of the chat it was branched from, as the gateway named it;
  /// null when the gateway did not.
  final String? parent;
}

/// A branch was made, but taking its last turns back failed, so it holds more
/// of the conversation than was asked for. [thread] is the branch.
class BranchIncomplete implements Exception {
  const BranchIncomplete(this.thread, this.cause);

  final BranchedThread thread;
  final Object cause;

  @override
  String toString() => 'BranchIncomplete(${cause.runtimeType})';
}

/// A transport that can say whether the server accepted the prompt of its
/// latest [ChatTransport.send], however that send ended afterwards. A sender
/// that must not ask twice (a question that cannot be repeated) reads it.
abstract interface class PromptAcknowledgement {
  /// True once `prompt.submit` was answered for the latest send: the server
  /// has the question even if the connection died before any frame.
  bool get promptAccepted;
}

/// Authenticated gateway RPC used by profile and group repositories.
abstract interface class GatewayRequester {
  Future<Map<String, Object?>> request(
    String method, [
    Map<String, Object?> params = const {},
  ]);

  /// Like [request], but a call that gets no answer within [timeout] throws
  /// `GatewayRequestTimeout` instead of closing the connection that running
  /// replies share.
  Future<Map<String, Object?>> requestKeepingConnection(
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  });

  /// [requestKeepingConnection], also saying which connection carried the call
  /// (a token like `GatewayConnectionTransport.gatewayConnection`), for a call
  /// whose meaning belongs to that connection.
  Future<(Map<String, Object?>, Object)> requestKeepingConnectionOnClient(
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  });

  /// Like [requestKeepingConnection], but only over [connection] (a token from
  /// `GatewayConnectionTransport.gatewayConnection` or the connection a call
  /// reported). When that connection is no longer the current one it throws
  /// `GatewayConnectionClosed` without opening another, for a call whose
  /// meaning belongs to the connection that made the earlier one: a viewer id
  /// is honoured only on the connection that minted it.
  Future<Map<String, Object?>> requestOn(
    Object connection,
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  });
}

/// Awaits protected persistence immediately before the prompt RPC.
/// [onNotSubmitted] runs only when preparation fails before that RPC starts.
/// [queueDispatchAllowed] rechecks local permission at the final pre-byte boundary.
abstract interface class QueueSubmissionTransport {
  Stream<ChatEvent> sendQueued({
    String? threadId,
    String? profile,
    required String text,
    List<OutgoingAttachment> attachments = const [],
    ModelChoice? model,
    required Future<void> Function() beforeSubmit,
    Future<void> Function()? onNotSubmitted,
    bool Function()? queueDispatchAllowed,
  });
}

abstract interface class ChatTransport {
  /// Commands available in the current session or new-chat profile.
  Future<List<SlashCommand>> slashCommands({String? threadId, String? profile});

  /// Executes a slash command immediately, even while a reply is active.
  /// [threadId] is the stored id; a null id creates a Hermes session first.
  Future<SlashCommandResult> runSlashCommand({
    String? threadId,
    String? profile,
    required String command,
  });

  /// Sends [text] to the thread [threadId], or starts a new thread when it is
  /// null, and streams the reply. The stream ends after [ReplyCompleted] or
  /// with an error if the connection or the request fails, a
  /// [ProfileUnavailableException] when [profile] no longer exists.
  ///
  /// [profile] is the Hermes profile the thread lives in. A thread id is only
  /// unique within a profile, so it must be the one the thread was listed
  /// under; null leaves it to the dashboard's own profile.
  ///
  /// Each of [attachments] is made available to the agent before [text] goes
  /// out. When one cannot be, nothing is sent and the stream ends with an
  /// [AttachmentException].
  ///
  /// [model] runs the thread on that model and effort from this message on;
  /// null leaves the thread on whatever it runs.
  ///
  /// [queued] asks Hermes to queue this message behind a turn still running
  /// in the thread, rather than let it redirect that turn.
  ///
  /// [submissionId] names this attempt and [inputId] names the prompt, across
  /// attempts: the gateway keys the admission on them, and a snapshot's
  /// `pending` rows carry the `inputId` back, so a lost answer can be matched
  /// without reading the text. Both are generated here when the caller has
  /// none, which is every send that does not retry the same prompt.
  ///
  /// [workspace] is the folder picked for a new chat. It is sent only when
  /// [threadId] is null; a resumed thread keeps the folder it has.
  ///
  /// [voiceTurn] marks a prompt spoken in a call: it runs on the profile's
  /// voice model route and never carries [queued]. [interrupted] (only with
  /// [voiceTurn]) says the user cut off the reply before it. A voice turn also
  /// reports every answer as a [PromptAccepted], `voice_stopped` included.
  ///
  /// [authorize] is asked right before `prompt.submit` is written, and again
  /// as it is written; once it says no, nothing is written and the stream
  /// ends with a [PromptNotSent] (never with a [SendFailure]).
  ///
  /// [onSubmitting] runs once, just before `prompt.submit` is written and
  /// never earlier. A send given one also ends with a [SendFailure] instead
  /// of the raw error (a [ProfileUnavailableException] and a
  /// [QueueSubmissionNotStarted] stay as they are), so the caller knows
  /// whether the server may have the prompt. A send without one fails as
  /// before. [PromptAcknowledgement.promptAccepted] says the server answered.
  Stream<ChatEvent> send({
    String? threadId,
    String? profile,
    required String text,
    List<OutgoingAttachment> attachments = const [],
    ModelChoice? model,
    bool queued = false,
    String? submissionId,
    String? inputId,
    WorkspaceChoice? workspace,
    void Function()? onSubmitting,
    bool voiceTurn = false,
    bool interrupted = false,
    bool Function()? authorize,
  });

  /// The turns Hermes starts on its own in [threadId] after the reply of the
  /// latest [send] ended: a goal continuation, a queued prompt, finished
  /// background work. Each one runs from [ReplyStarted] to [ReplyCompleted],
  /// and a [ThreadTitled] may arrive between two. Empty when there is no such
  /// reply to follow. A reply still running when the connection drops is
  /// picked up again rather than failed, when the server still has it
  /// running; only a reply the server has since lost ends with an error.
  /// Cancel the stream to stop listening.
  Stream<ChatEvent> followUps(String threadId, {String? profile});

  /// Which sessions are mid-turn right now, by stored session id: `working`
  /// while a turn runs, `waiting` while it waits for the user's answer. A
  /// turn started outside this client (the TUI, another device) shows up
  /// here without this client ever having streamed it. A transport that
  /// cannot ask returns an empty map. With [profile], the sessions of that
  /// profile.
  Future<Map<String, String>> activeStatuses({String? profile});

  /// Like [activeStatuses], but null unless the server really answered: an
  /// offline socket, an older server without the method, an error answer and
  /// an unreadable one are null, never an empty map. Only a real answer says a
  /// session is not running, so only a real answer may release what waits for
  /// that (Retry and Edit of a reply whose turn may still run).
  Future<Map<String, String>?> activeStatusesAnswered({String? profile});

  /// Makes sure the connection still works, for when the app comes back from
  /// sleep: iOS and Android drop sockets then, often without saying so. A
  /// connection that does not answer is closed; a reply that was running on
  /// it is picked up again on a fresh connection rather than failed, and the
  /// next [send] opens a new one regardless. Does nothing when no connection
  /// is open.
  Future<void> checkConnection();

  /// Answers an approval the agent is waiting on with one of its choices.
  /// Returns false when the request is no longer pending, and throws when the
  /// call itself fails.
  Future<bool> answerApproval(String requestId, String choice);

  /// Answers a clarify request, or one question of a batch when [questionId]
  /// is given. An empty [values] skips: without a [questionId] that cancels the
  /// whole request. Returns false when the request is no longer pending, and
  /// throws when the call itself fails.
  Future<bool> answerClarify(
    String requestId,
    List<String> values, {
    String? questionId,
    bool multiSelect = false,
  });

  /// Answers request [requestId] of [profile] although this transport may
  /// never have seen it, as for an answer given in a notification while the
  /// app was away. [threadId] is the chat that asked; it is needed for a
  /// request the server [raisedAsEvent] rather than as a request. Nothing is
  /// sent after [deadline]: the call throws a [TimeoutException] instead.
  /// Returns false when the request is no longer pending, and throws when the
  /// call itself fails.
  Future<bool> answerOpenRequest(
    String requestId,
    OpenRequestAnswer answer, {
    String? threadId,
    String? profile,
    bool raisedAsEvent = false,
    DateTime? deadline,
  });

  /// The approvals the live session [threadId] (a stored id) is waiting on,
  /// with the command and the choices Hermes offers for each. Empty when the
  /// session is not live in the gateway, as for a request that was answered
  /// meanwhile. Throws when the call itself fails.
  Future<List<ApprovalRequest>> pendingApprovals({
    required String threadId,
    String? profile,
  });

  /// Answers a masked vault prompt: the login to save for [origin], the
  /// master password of [backend], or the one-time code. An empty everything
  /// skips the request: Hermes carries on as if the user declined. Returns
  /// false when the request is no longer pending, and throws when the call
  /// itself fails.
  Future<bool> answerVault(
    String requestId,
    VaultKind kind, {
    String identifier = '',
    String password = '',
    String code = '',
  });

  /// Stops the reply being written to the thread [threadId]. The reply then
  /// ends as [ReplyCompleted] with `stopped` set. Returns false when nothing is
  /// running there, and throws when the call itself fails.
  Future<bool> stopReply(String threadId, {String? profile});

  /// Drops the last prompt of the idle thread [threadId] and everything after
  /// it, so the prompt can be sent again or edited; [retry] says it will be
  /// sent again. Returns how many messages went, or null when the server
  /// cannot undo. Throws when the call itself fails, as while a reply runs.
  Future<int?> undoLastTurn(
    String threadId, {
    String? profile,
    bool retry = false,
  });

  /// Copies the idle thread [threadId] into a new chat of the same profile
  /// that keeps a link to it, and then drops the last [dropTurns] prompts of
  /// the copy with everything after them, so the copy ends where the
  /// conversation is to branch. Hermes copies the prompts and replies that
  /// have text, not tool calls. Returns null when the server cannot branch;
  /// throws [BranchIncomplete] when the copy exists but its turns could not
  /// all be dropped, and anything else when the call itself fails.
  ///
  /// [idempotencyKey] names this one branch to the server, so that asking
  /// again with the same key after a lost answer returns the branch the first
  /// ask made instead of a second one. The call itself is sent once.
  Future<BranchedThread?> branchThread(
    String threadId, {
    String? profile,
    int dropTurns = 0,
    String? idempotencyKey,
  });

  /// Whether the server branches chats: false once it has said it knows no
  /// branch method, true once a branch worked, null until it has said (which
  /// callers treat as "offer it").
  bool? get branchSupported;

  /// Skips a request the app cannot answer, a secret or a sudo password, by
  /// answering it with an empty value: Hermes carries on without it. Returns
  /// false when the request is no longer pending, and throws when the call
  /// itself fails.
  Future<bool> skipUnsupported(String requestId, UnsupportedKind kind);

  Future<void> close();
}
