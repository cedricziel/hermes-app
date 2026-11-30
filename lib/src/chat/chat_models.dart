/// Chat-side data model for the thread UI. These are UI-facing types only —
/// deliberately independent of the transport shape of Hermes Agent's session
/// API, so that API can change without reshaping every widget in
/// `lib/src/chat/widgets/`.
library;

import 'dart:typed_data';

import 'reactions/reaction_state.dart';

import '../models/model_provider_option.dart';
import '../bot_mode/bot_chat_context.dart';
import '../workspaces/workspace_models.dart' show WorkspaceChoice;
import 'chat_transport.dart' show ReplyStatusKind;
import 'chat_warning_state.dart';
import 'tool_label.dart';

export 'tool_label.dart';

enum ChatRole { user, assistant }

enum MessageStatus { sent, thinking, streaming, error }

/// Why a reply was settled without an ending the server gave it, so the note
/// under it says what is true (see [ChatMessage.loss]).
enum ReplyLoss {
  /// Hermes restarted (its replay epoch changed) and its turn died with it.
  restarted,

  /// The server answered and no longer has the turn or its session.
  notOnServer,

  /// The server could not be made to say how the turn ended.
  unconfirmed,
}

/// What a failed reply says when the server gave no explanation of its own
/// (see [ChatMessage.failure]). The widget layer words it, so it follows the
/// locale of the screen that shows it.
enum ReplyFailure {
  /// The send or the stream broke and nothing more is known.
  generic,

  /// The profile the reply was sent for is gone.
  profileUnavailable,
}

/// Why a stored chat's transcript has nothing to show yet: its messages are
/// being read, or reading them failed.
enum ChatHistoryStatus { loading, failed }

/// What the first item of a transcript says about the older messages of a
/// chat that already shows its newest ones: their read failed
/// ([ChatEarlierMessagesStatus.failed]) or Retry is reading them again.
enum ChatEarlierMessagesStatus { failed, retrying }

/// Where a tool call stands. [cancelled] is a call the reply stopped before
/// it finished, or one the model began to write but never ran.
enum ToolCallStatus { running, completed, warning, error, cancelled }

/// The tool whose calls drive the bot's own screen (the Bot Screen).
const String kComputerUseTool = 'computer_use';

/// A single tool invocation surfaced inline in an assistant message, e.g.
/// Hermes running a shell command or a web search on the user's behalf.
class ToolCall {
  const ToolCall({
    required this.name,
    required this.summary,
    this.id = '',
    this.status = ToolCallStatus.completed,
    this.args,
    this.result = '',
    this.resultData,
    this.diff = '',
    this.reasoning = '',
    this.preparing = false,
    this.startedAt,
    this.duration,
    this.outputRisk,
    this.runtimeId = '',
    this.warningGeneration,
    this.labels = const [],
  });

  /// Hermes' id for the call, which its result answers. Empty when the
  /// server sent none.
  final String id;

  final String name;

  /// Human-readable tool identities supplied by newer Hermes gateways.
  final List<ToolLabel> labels;

  /// A one-line preview of what the call works on, such as the command or
  /// the path.
  final String summary;

  final ToolCallStatus status;

  /// The arguments the model passed, when known.
  final Map<String, Object?>? args;

  /// What the model reasoned just before it made this call.
  final String reasoning;

  /// What the tool returned, as text; empty until it finishes or when the
  /// history did not keep it.
  final String result;

  /// [result] as the tool returned it, a decoded JSON object or list when it
  /// was one, for the cards that show a tool's result in its own shape.
  final Object? resultData;

  /// A unified diff of the file the call changed, for edits; may carry ANSI
  /// colour codes.
  final String diff;

  /// The model is still writing the call's arguments; it has not run yet.
  final bool preparing;

  /// When the call began running, for its elapsed time. Unknown for calls
  /// read from history.
  final DateTime? startedAt;

  /// How long the call ran, once it finished.
  final Duration? duration;
  final ToolOutputRisk? outputRisk;
  final String runtimeId;
  final int? warningGeneration;

  ToolCall copyWith({
    String? id,
    String? summary,
    ToolCallStatus? status,
    Map<String, Object?>? args,
    String? result,
    Object? resultData,
    String? diff,
    String? reasoning,
    bool? preparing,
    DateTime? startedAt,
    Duration? duration,
    ToolOutputRisk? outputRisk,
    String? runtimeId,
    int? warningGeneration,
    List<ToolLabel>? labels,
  }) => ToolCall(
    id: id ?? this.id,
    name: name,
    summary: summary ?? this.summary,
    status: status ?? this.status,
    args: args ?? this.args,
    result: result ?? this.result,
    resultData: resultData ?? this.resultData,
    diff: diff ?? this.diff,
    reasoning: reasoning ?? this.reasoning,
    preparing: preparing ?? this.preparing,
    startedAt: startedAt ?? this.startedAt,
    duration: duration ?? this.duration,
    outputRisk: outputRisk ?? this.outputRisk,
    runtimeId: runtimeId ?? this.runtimeId,
    warningGeneration: warningGeneration ?? this.warningGeneration,
    labels: labels ?? this.labels,
  );

  ToolCall withStatus(ToolCallStatus status, {String? result}) =>
      copyWith(status: status, result: result);
}

/// Where a delegated subagent stands, mirroring the gateway's
/// `SubagentStatus`: [failed] covers `failed`, `error` and `timeout`; the
/// rest are terminal except [running] (and its spawn-accepted start).
enum SubagentStatus { running, completed, failed, interrupted }

/// One delegated subagent of a reply, as the gateway's `subagent.*` events
/// relay it. [parentId], [depth] and [index] rebuild the spawn tree: an
/// unknown or missing [parentId] makes a top-level spawn of the reply.
class Subagent {
  const Subagent({
    required this.id,
    required this.goal,
    this.parentId,
    this.depth = 0,
    this.index = 0,
    this.count = 1,
    this.status = SubagentStatus.running,
    this.toolCount,
    this.lastTool,
    this.lastToolPreview,
    this.summary,
    this.duration,
    this.model,
    this.childSessionId,
    this.startedAt,
  });

  /// The gateway's id for the child; stable across its events.
  final String id;

  /// What the child was asked to do — its card's headline.
  final String goal;

  /// The parent's id, when this child was itself delegated by a subagent.
  final String? parentId;

  /// Nesting depth (0 = a spawn of the reply) and where in the parent's
  /// batch this child sits, for a stable render order.
  final int depth;
  final int index;

  /// How many children [parentId]'s batch asked for in total.
  final int count;

  final SubagentStatus status;

  final int? toolCount;

  /// The last tool the child started, and the preview of what it is (or was)
  /// working on — its card's live activity line.
  final String? lastTool;
  final String? lastToolPreview;

  /// What the child delivered, once it finished.
  final String? summary;

  final Duration? duration;

  final String? model;

  final String? childSessionId;

  /// When the child started running, for its elapsed time while it runs.
  final DateTime? startedAt;

  Subagent copyWith({
    String? parentId,
    String? goal,
    int? depth,
    int? index,
    int? count,
    SubagentStatus? status,
    int? toolCount,
    String? lastTool,
    String? lastToolPreview,
    String? summary,
    Duration? duration,
    String? model,
    String? childSessionId,
    DateTime? startedAt,
  }) => Subagent(
    id: id,
    goal: goal?.isEmpty != true ? (goal ?? this.goal) : this.goal,
    parentId: parentId ?? this.parentId,
    depth: depth ?? this.depth,
    index: index ?? this.index,
    count: count == null || count == 0 ? this.count : count,
    status: status ?? this.status,
    toolCount: toolCount ?? this.toolCount,
    lastTool: lastTool ?? this.lastTool,
    lastToolPreview: lastToolPreview ?? this.lastToolPreview,
    summary: summary ?? this.summary,
    duration: duration ?? this.duration,
    model: model ?? this.model,
    childSessionId: childSessionId ?? this.childSessionId,
    startedAt: startedAt ?? this.startedAt,
  );
}

enum InputRequestStatus { pending, answered, expired }

/// Something the agent asked the user mid-turn and is waiting on.
sealed class InputRequest {
  const InputRequest({
    required this.requestId,
    this.status = InputRequestStatus.pending,
  });

  final String requestId;
  final InputRequestStatus status;

  InputRequest withStatus(InputRequestStatus status);
}

/// The agent wants to run something that needs the user's consent.
final class ApprovalRequest extends InputRequest {
  const ApprovalRequest({
    required super.requestId,
    required this.command,
    required this.description,
    required this.choices,
    super.status,
    this.choice,
    this.toolName = '',
    this.toolCallIndex,
  });

  final String command;
  final String description;

  /// The tool that asked, when Hermes names it.
  final String toolName;

  /// The index, in its reply's [ChatMessage.toolCalls], of the running call
  /// this approval holds up, so the card can show it inside that call. Null
  /// when it could not be told which call asked.
  final int? toolCallIndex;

  ApprovalRequest forToolCall(int index) => ApprovalRequest(
    requestId: requestId,
    command: command,
    description: description,
    choices: choices,
    status: status,
    choice: choice,
    toolName: toolName,
    toolCallIndex: index,
  );

  /// What the agent lets the user pick: some of `once`, `session`, `always`,
  /// and `deny`.
  final List<String> choices;

  /// What the user picked, once answered.
  final String? choice;

  ApprovalRequest answered(String choice) => ApprovalRequest(
    requestId: requestId,
    command: command,
    description: description,
    choices: choices,
    status: InputRequestStatus.answered,
    choice: choice,
    toolName: toolName,
    toolCallIndex: toolCallIndex,
  );

  @override
  ApprovalRequest withStatus(InputRequestStatus status) => ApprovalRequest(
    requestId: requestId,
    command: command,
    description: description,
    choices: choices,
    status: status,
    choice: choice,
    toolName: toolName,
    toolCallIndex: toolCallIndex,
  );
}

class ClarifyQuestion {
  const ClarifyQuestion({
    required this.qid,
    required this.question,
    this.choices = const [],
    this.multiSelect = false,
  });

  /// Empty for the single-question form, which has no ids.
  final String qid;
  final String question;

  /// Empty means the question is open-ended.
  final List<String> choices;
  final bool multiSelect;
}

/// The agent asks one question, or a batch of them, and waits for answers.
final class ClarifyRequest extends InputRequest {
  const ClarifyRequest({
    required super.requestId,
    required this.questions,
    this.batch = false,
    super.status,
    this.answers = const {},
  });

  final List<ClarifyQuestion> questions;

  /// Whether the gateway wants one answer per `qid` instead of a single one.
  final bool batch;

  /// The values given per `qid`, once answered. Empty when the user skipped.
  final Map<String, List<String>> answers;

  ClarifyRequest answeredWith(Map<String, List<String>> answers) =>
      ClarifyRequest(
        requestId: requestId,
        questions: questions,
        batch: batch,
        status: InputRequestStatus.answered,
        answers: answers,
      );

  @override
  ClarifyRequest withStatus(InputRequestStatus status) => ClarifyRequest(
    requestId: requestId,
    questions: questions,
    batch: batch,
    status: status,
    answers: answers,
  );
}

/// Which masked vault prompt Hermes raised.
enum VaultKind { saveLogin, unlock, code }

/// The agent asks the user, through a masked prompt this app renders itself,
/// for a credential the conversation must never see: a login to save for a
/// site, an external password manager's master password, or a one-time code.
final class VaultRequest extends InputRequest {
  const VaultRequest({
    required super.requestId,
    required this.kind,
    this.origin = '',
    this.site = '',
    this.backend = '',
    this.displayName = '',
    this.hint = '',
    super.status,
    this.identifier = '',
    this.provided = false,
  });

  final VaultKind kind;

  /// The page the login is saved for; empty for the other kinds.
  final String origin;

  /// The site the prompt names the user by: the host of [origin] for a
  /// save-login, the code's site for a one-time code.
  final String site;

  /// The password manager to unlock, and its display name; empty for the
  /// other kinds.
  final String backend;
  final String displayName;
  final String hint;

  /// The identifier the user gave, once answered — a username or email, not
  /// itself a secret. The password and the one-time code live only in the
  /// answer frame; the card keeps whether one was sent.
  final String identifier;

  /// Whether the user submitted a value, as opposed to declining. [withStatus]
  /// keeps it, so a declined card stays declined when it expires late.
  final bool provided;

  VaultRequest answered({String? identifier, bool? provided}) => VaultRequest(
    requestId: requestId,
    kind: kind,
    origin: origin,
    site: site,
    backend: backend,
    displayName: displayName,
    hint: hint,
    status: InputRequestStatus.answered,
    identifier: identifier ?? this.identifier,
    provided: provided ?? true,
  );

  @override
  VaultRequest withStatus(InputRequestStatus status) => VaultRequest(
    requestId: requestId,
    kind: kind,
    origin: origin,
    site: site,
    backend: backend,
    displayName: displayName,
    hint: hint,
    status: status,
    identifier: identifier,
    provided: provided,
  );
}

enum UnsupportedKind { secret, sudo }

/// The agent asked for something this app cannot ask the user for yet, such
/// as a secret value or a sudo password, and waits for it elsewhere. Nothing
/// the gateway attached to the request is kept.
final class UnsupportedRequest extends InputRequest {
  const UnsupportedRequest({
    required super.requestId,
    required this.kind,
    super.status,
  });

  final UnsupportedKind kind;

  @override
  UnsupportedRequest withStatus(InputRequestStatus status) =>
      UnsupportedRequest(requestId: requestId, kind: kind, status: status);
}

enum AttachmentKind { image, file }

/// A file that travelled with a message: one the user attached, or one read
/// back from the stored thread.
class ChatAttachment {
  const ChatAttachment({
    required this.name,
    required this.kind,
    this.path,
    this.remotePath,
    this.size,
    this.bytes,
  });

  final String name;
  final AttachmentKind kind;

  /// Where the file the user picked lives on this device, for the thumbnail.
  /// Null for an attachment read back from the server.
  final String? path;

  /// The path the server stored it under, as the thread history names it.
  /// Null for an attachment that was just sent from here.
  final String? remotePath;

  /// Null when unknown, as for a file read back from history.
  final int? size;

  /// The content, when the history embedded it (an inline data URL).
  final Uint8List? bytes;

  /// Hermes TTS normally delivers MP3 to the dashboard; other configured
  /// providers can return these audio containers. Keep the file kind so
  /// history, saving and dragging continue to use the attachment pipeline.
  bool get isAudio =>
      kind == AttachmentKind.file &&
      name.contains('.') &&
      const {
        'mp3',
        'm4a',
        'aac',
        'wav',
        'ogg',
        'oga',
        'opus',
        'flac',
        'aif',
        'aiff',
      }.contains(name.split('.').last.toLowerCase());

  /// The server path the app can ask Hermes for the file under: the
  /// [remotePath] when it is absolute. A path relative to the session's
  /// workspace, such as `attachments/x.pdf`, cannot be fetched.
  String? get fetchPath {
    final path = remotePath;
    return path != null && isAbsoluteServerPath(path) ? path : null;
  }
}

final _absoluteServerPath = RegExp(r'^(?:/|[A-Za-z]:[\\/])');

/// Whether [path] is absolute on a POSIX or Windows server.
bool isAbsoluteServerPath(String path) => _absoluteServerPath.hasMatch(path);

final _pathSeparator = RegExp(r'[/\\]');

/// The last part of a POSIX or Windows [path], or [path] itself when it has
/// none.
String fileNameOf(String path) => path
    .split(_pathSeparator)
    .lastWhere((part) => part.isNotEmpty, orElse: () => path);

/// The `display_kind` of a user row that steered a running turn.
const kSteerDisplayKind = 'steer';

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    this.canonicalRow,
    this.submittedText,
    this.displayText,
    this.displayKind,
    this.finishReason,
    required this.createdAt,
    this.status = MessageStatus.sent,
    this.toolCalls = const [],
    this.inputRequests = const [],
    this.inputRequestSlots = const {},
    this.attachments = const [],
    this.reasoning = '',
    this.sealedProse = const [],
    this.subagents = const [],
    this.error,
    this.failure,
    this.loss,
  }) : reasoningActive = status == MessageStatus.thinking,
       thinkingStarted = status == MessageStatus.thinking && toolCalls.isEmpty;

  final String id;
  final ChatRole role;

  /// Backend row identity; live user rows require their verified submit receipt.
  DurableReactionRow? canonicalRow;

  /// The text still being written: everything since the last [sealedProse]
  /// entry, or the whole reply when it never wrote text before a tool call.
  String content;

  /// The prompt sent to Hermes when [content] is a display-only command label.
  final String? submittedText;

  /// Backend-provided transcript display text, separate from the original content.
  final String? displayText;

  /// How Hermes types a stored row (`display_kind`): null for an ordinary
  /// message, `steer` for words the user folded into a running turn, or a
  /// kind Hermes wrote itself, such as `auto_continue` (the note that resumes
  /// an interrupted turn) or `model_switch`.
  final String? displayKind;

  /// Why Hermes ended a stored assistant row (`finish_reason`), null for a
  /// row from this app's own turns or one without it.
  final String? finishReason;

  /// Whether this is a prompt the user wrote, the rows Hermes counts as turns
  /// when it undoes one: a user message that Hermes did not type, or a steer.
  bool get isPrompt =>
      role == ChatRole.user &&
      (displayKind == null || displayKind == kSteerDisplayKind);

  /// What the model reasoned after its last tool call, before answering, when
  /// the gateway shares it. Earlier reasoning belongs to [toolCalls].
  String reasoning;

  /// Live reasoning is separate from an answer that is still streaming.
  bool reasoningActive;

  /// A live reply began with the waiting disclosure. It stays while the reply
  /// runs, even if this model never shares reasoning text, and goes when the
  /// reply ends without any, since history does not invent it.
  final bool thinkingStarted;
  final DateTime createdAt;

  /// When the reply finished while the app was open, as the local clock read
  /// it: the completion, the failure or the loss that settled it. Null while
  /// it runs and for a reply read from history, which keeps the stored row's
  /// time in [createdAt] instead. The action row shows this time when it has
  /// one, so a live reply does not move to its prompt's time after reopening.
  DateTime? finishedAt;
  MessageStatus status;

  /// The user stopped this reply after some of it had streamed, so it is not
  /// the whole answer. Known only to this app, not to reloaded history.
  bool stopped = false;

  /// This reply replaced the one a Retry or an Edit took back. Known only to
  /// this app: Hermes stores no such flag, so reloaded history does not show it.
  bool regenerated = false;
  List<ToolCall> toolCalls;
  List<InputRequest> inputRequests;

  /// The delegated subagents of this reply, in the order they spawned. The
  /// gateway relays their lifecycle as `subagent.*` events on the reply's
  /// session; read-from-history replies do not carry them yet.
  List<Subagent> subagents;

  /// What Hermes' background review reported after reading this reply, one
  /// entry per item, including proposals. Shown in the inspector. Live only:
  /// the history does not record it.
  List<String> reviewNotes = const [];

  /// Where each of [inputRequests] arrived, by request id, so its card
  /// renders after the call that asked and before whatever followed. A
  /// request missing here renders after everything but the text.
  Map<String, InputRequestSlot> inputRequestSlots;

  /// Text the model wrote and then moved on from — before starting a tool
  /// call, or checkpointed by the gateway — in the order it arrived. Empty
  /// for a reply that never interleaved text with tool calls; [content]
  /// alone already reads correctly then.
  List<SealedProse> sealedProse;

  /// What the sender attached, shown above the text.
  final List<ChatAttachment> attachments;

  /// Why the reply failed, as the server said it, shown under whatever text it
  /// kept. Null with [MessageStatus.error] means the server gave no
  /// explanation: [failure] (or [loss]) says what is shown instead.
  String? error;

  /// With [MessageStatus.error], no [error] and no [loss]: which wording the
  /// widget layer gives the failure. Null reads as [ReplyFailure.generic].
  ReplyFailure? failure;

  /// With [MessageStatus.error]: the server may still be running this reply's
  /// turn, because the reply ended on a lost connection or on a server that
  /// could not be made to say how the turn ended, not on an answer of the
  /// server's. Retry, Edit and Branch are held while it is set, since the
  /// server would answer them busy, or run the prompt twice. It is cleared
  /// when the server lists the session as not running, or when a completion
  /// reaches the reply.
  bool serverMayRun = false;

  /// With [MessageStatus.error] and no [error]: the reply was settled because
  /// the server no longer has its turn, or could not confirm how it ended. It
  /// is shown with a note that says which, not as a failure. A completion that
  /// arrives later clears it.
  ReplyLoss? loss;

  /// What the agent is doing now, shown in the thinking row. Null keeps the
  /// generic label. Setting it clears [activityKind].
  String? get activity => _activity;
  set activity(String? value) {
    _activity = value;
    activityKind = null;
  }

  String? _activity;

  /// A status worded by the widget layer, in place of [activity].
  ReplyStatusKind? activityKind;

  /// The turn ended without its completion, so [content] is what streamed,
  /// taken as final. A completion that arrives later still applies.
  bool settledWithoutCompletion = false;

  /// The client settled this reply as failed on its own evidence — the stream
  /// ended before a completion — so the turn may still finish and its
  /// completion may fill this bubble later. Only such a reply is adopted by a
  /// late completion (`_failedReply`); a failure the server answered never is.
  bool lateCompletionExpected = false;

  /// An error event arrived for this reply and no completion has come yet.
  bool errorEventSeen = false;

  /// The message of a held error event. It is shown only if the turn settles
  /// without a completion that would carry its own error.
  String? pendingError;

  /// The connection to Hermes dropped while this reply ran and could not be
  /// won back in time, but the server may well still be running the turn. The
  /// reply stays pending with what it had (text and running tool calls
  /// included, none of them marked failed) and says so, until the thread is
  /// picked up again or the server says the turn is over. See
  /// [markReconnecting].
  bool reconnecting = false;

  /// How many times this reply entered [reconnecting], so a screen reader is
  /// told once per loss and not each time the row is built.
  int reconnectEpisodes = 0;

  /// With [reconnecting]: nothing is trying any more (the tries ran out), and
  /// the reply is picked up again when the app comes to the front or the chat
  /// is opened. The note says so instead of claiming to reconnect.
  bool reconnectIdle = false;

  bool get isPending =>
      status == MessageStatus.thinking || status == MessageStatus.streaming;

  bool get awaitingInput =>
      inputRequests.any((r) => r.status == InputRequestStatus.pending);
}

/// A run of text the model wrote before [beforeToolCall] tool calls had
/// started (the index into [ChatMessage.toolCalls] at the moment it was
/// sealed), so it renders in between the right two tool runs instead of
/// always after every one of them.
class SealedProse {
  const SealedProse(
    this.text, {
    required this.beforeToolCall,
    this.awaitingCheckpoint = false,
    this.streamed,
  });

  final String text;
  final int beforeToolCall;

  /// The text as it streamed, when a checkpoint rewrote [text] afterwards.
  /// Hermes' snapshot of a running turn joins the streamed form.
  final String? streamed;

  /// Sealed from what streamed, when the model began writing a tool call;
  /// Hermes' checkpoint for the same text is still to come and replaces it.
  final bool awaitingCheckpoint;
}

/// How many tool calls had started and how many [ChatMessage.sealedProse]
/// entries were sealed when an input request arrived.
typedef InputRequestSlot = ({int toolCalls, int sealed});

class ChatThread {
  ChatThread({
    required this.id,
    required this.title,
    required this.updatedAt,
    this.pinned = false,
    this.folderPath,
    this.workingDirectory,
    this.branch,
    this.branchParentId,
    this.remote = false,
    this.named = false,
    this.unread = false,
    this.runtimeRevision,
    this.runtimeGeneration,
    this.modelChoice,
    this.botContext,
    List<ChatMessage>? messages,
  }) : messages = messages ?? [];

  BotChatContext? botContext;
  bool get isCanonicalBotChat => botContext != null;

  String id;
  String title;
  DateTime updatedAt;
  bool pinned;
  String? folderPath;

  /// The row's runtime revision and generation (`runtime_revision`,
  /// `runtime_generation`), which a session mutation must name since Hermes
  /// 0.23. Null when the server did not send them.
  int? runtimeRevision;
  int? runtimeGeneration;

  /// The folder the chat runs in as the server stored it (`cwd`), unlike
  /// [folderPath], which is the git root when there is one.
  String? workingDirectory;

  /// The git branch stored with the chat (`git_branch`), when known.
  String? branch;

  /// The stored id of the chat this one was branched from (the `_branched_from`
  /// marker), when it is one. A chat Hermes continued after compression or
  /// started as a sub-agent has none. The parent may be gone.
  String? branchParentId;

  /// Whether this chat was branched from another.
  bool get isBranch => branchParentId != null;

  /// The folder picked for this chat before it exists, kept in memory and
  /// dropped once the chat is created. Never stored.
  WorkspaceChoice? workspaceChoice;

  /// Whether the Hermes dashboard holds this thread, as opposed to a local
  /// draft or mock data.
  bool remote;

  /// Whether [title] is a name the gateway or the server gave the chat, as
  /// opposed to one made from the prompt, a file name or the first message.
  /// Only a name may leave the app for a watch face.
  bool named;

  /// Whether the dashboard holds this chat as unread: activity it has not
  /// been opened for since, or a delivery the agent started for the user.
  bool unread;
  final List<ChatMessage> messages;

  /// The model picked for this thread; null runs the profile's default.
  ModelChoice? modelChoice;

  String get preview =>
      messages.isEmpty ? 'No messages yet' : messages.last.content;

  /// Whether a reply is still thinking or streaming. A reply that waits for
  /// the user's answer counts, since its turn has not ended.
  bool get isReplying => messages.any((m) => m.isPending);
}

/// A stretch of a search hit's text, [match] when the search found it.
typedef SnippetPart = ({String text, bool match});

/// A chat the session search found, with the text that matched.
class ThreadSearchHit {
  const ThreadSearchHit({
    required this.id,
    required this.title,
    required this.snippet,
    required this.updatedAt,
    this.profile,
    this.branch = false,
  });

  final String id;
  final String title;
  final List<SnippetPart> snippet;
  final DateTime updatedAt;

  /// The profile the chat belongs to, when the search said.
  final String? profile;

  /// Whether the chat was branched from another: the result row shows a glyph
  /// before the title.
  final bool branch;

  /// This hit as the hit of a branch.
  ThreadSearchHit asBranch() => ThreadSearchHit(
    id: id,
    title: title,
    snippet: snippet,
    updatedAt: updatedAt,
    profile: profile,
    branch: true,
  );
}

/// The larger of two runtime revisions: the server's revision only grows, so a
/// read issued before a mutation's answer cannot push the thread's back.
int? newerRuntimeRevision(int? held, int? read) =>
    held == null ? read : (read == null || held >= read ? held : read);
