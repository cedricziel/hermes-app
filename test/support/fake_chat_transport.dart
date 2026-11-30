import 'dart:async';

import 'package:hermes_app/src/chat/agent_work_transport.dart';
import 'package:hermes_app/src/chat/chat_models.dart'
    show ApprovalRequest, UnsupportedKind, VaultKind;
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/slash_command.dart';
import 'package:hermes_app/src/models/model_provider_option.dart';
import 'package:hermes_app/src/workspaces/workspace_models.dart';

/// A [ChatTransport] the test drives by hand: every [send] is recorded and
/// its reply stream is fed through the returned [FakeSend].
class FakeChatTransport
    implements ChatTransport, PromptAcknowledgement, AgentWorkTransport {
  final sends = <FakeSend>[];
  bool closed = false;

  /// Whether the chat's session is attached on the current connection, as far
  /// as [readAttached] is concerned.
  bool agentSessionAttached = true;

  /// Every agent read and action sent, in order: its method and params, with
  /// the thread and profile it was addressed to.
  final agentReads = <FakeAgentCall>[];
  final agentActions = <FakeAgentCall>[];

  /// Answers an agent read or action. A thrown error is what the transport
  /// throws (a `GatewayRpcException`, `GatewayRequestTimeout`, ...).
  FutureOr<Map<String, Object?>> Function(FakeAgentCall call)? agentAnswer;

  @override
  Future<Map<String, Object?>?> readAttached(
    String threadId, {
    String? profile,
    required String method,
    Map<String, Object?> params = const {},
    required Duration timeout,
  }) async {
    if (!agentSessionAttached) return null;
    final call = FakeAgentCall(threadId, profile, method, params);
    agentReads.add(call);
    return (agentAnswer ?? (_) => const {})(call);
  }

  @override
  Future<Map<String, Object?>> act(
    String threadId, {
    String? profile,
    required String method,
    Map<String, Object?> params = const {},
    required Duration timeout,
  }) async {
    final call = FakeAgentCall(threadId, profile, method, params);
    agentActions.add(call);
    return (agentAnswer ?? (_) => const {})(call);
  }

  /// What [promptAccepted] reports: whether the server answered the submit.
  @override
  bool promptAccepted = false;

  List<SlashCommand> availableSlashCommands = const [];
  final catalogGates = <Completer<List<SlashCommand>>>[];
  final catalogContexts = <(String?, String?)>[];
  final slashRuns = <String>[];
  final slashContexts = <(String?, String?)>[];
  SlashCommandResult? slashResult;
  Completer<SlashCommandResult>? slashGate;

  @override
  Future<List<SlashCommand>> slashCommands({
    String? threadId,
    String? profile,
  }) async {
    catalogContexts.add((threadId, profile));
    if (catalogGates.isNotEmpty) return catalogGates.removeAt(0).future;
    return availableSlashCommands;
  }

  @override
  Future<SlashCommandResult> runSlashCommand({
    String? threadId,
    String? profile,
    required String command,
  }) async {
    slashRuns.add(command);
    slashContexts.add((threadId, profile));
    if (slashGate case final gate?) return gate.future;
    return slashResult ??
        SlashCommandResult(
          threadId: threadId ?? 'slash-thread',
          output: 'Done',
        );
  }

  @override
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
  }) {
    final send = FakeSend(
      threadId: threadId,
      profile: profile,
      text: text,
      attachments: attachments,
      model: model,
      queued: queued,
      submissionId: submissionId,
      inputId: inputId,
      workspace: workspace,
      onSubmitting: onSubmitting,
      voiceTurn: voiceTurn,
      interrupted: interrupted && voiceTurn,
      authorize: authorize,
    );
    sends.add(send);
    return send._events.stream;
  }

  /// The latest follow-up stream asked for, by thread: feed it with
  /// [FakeFollowUps]. One asked for again after it was listened to is new,
  /// like the gateway's after a later send.
  final followUpStreams = <String, FakeFollowUps>{};
  var followUpCalls = 0;

  @override
  Stream<ChatEvent> followUps(String threadId, {String? profile}) {
    followUpCalls++;
    var follow = followUpStreams[threadId];
    if (follow == null || follow._listened || follow._events.isClosed) {
      follow = followUpStreams[threadId] = FakeFollowUps();
    }
    return follow._events.stream;
  }

  var connectionChecks = 0;

  @override
  Future<void> checkConnection() async => connectionChecks++;

  /// Session id → status, as [ChatController.refreshActive] reads it.
  final active = <String, String>{};

  /// What [activeStatuses] answers for a profile asked about by name.
  final activeInProfile = <String, Map<String, String>>{};

  /// When set, [activeStatuses] throws it: the server cannot be asked.
  Object? activeError;

  /// The profiles [activeStatuses] was asked about, in order.
  final activeAsked = <String?>[];

  @override
  Future<Map<String, String>> activeStatuses({String? profile}) async {
    activeAsked.add(profile);
    if (activeError case final error?) throw error; // ignore: only_throw_errors
    if (activeUnanswered) return const {};
    return Map.of(profile == null ? active : activeInProfile[profile] ?? {});
  }

  /// What the real transport answers when the server cannot be asked: no
  /// answer at all, which is not an empty list ([activeError] makes it so).
  @override
  Future<Map<String, String>?> activeStatusesAnswered({String? profile}) async {
    if (answeredError case final error?) {
      throw error; // ignore: only_throw_errors
    }
    if (activeError != null || activeUnanswered) return null;
    activeAsked.add(profile);
    final answer = Map<String, String>.of(
      profile == null ? active : activeInProfile[profile] ?? {},
    );
    // The answer is what the server said when asked, not when it arrives.
    if (answeredGate case final gate?) {
      answeredGate = null;
      await gate.future;
    }
    return answer;
  }

  /// When set, the next [activeStatusesAnswered] answers only once it
  /// completes (a probe in flight); later asks go straight through.
  Completer<void>? answeredGate;

  /// The server answers nothing usable (offline, an error, a bad list), as
  /// the real transport's [activeStatuses] reports it: an empty map.
  bool activeUnanswered = false;

  /// When set, [activeStatusesAnswered] throws it (a bug, not an answer).
  Object? answeredError;

  final approvalAnswers = <(String, String)>[];
  final clarifyAnswers =
      <
        ({
          String requestId,
          List<String> values,
          String? questionId,
          bool multiSelect,
        })
      >[];

  /// What the answer calls report; false means the request is gone.
  bool accepts = true;

  /// When set, the answer calls throw it.
  Object? answerError;

  /// When set, the Nth clarify call (1-based, counted across the whole
  /// transport) throws; the others go through.
  int? failClarifyCallNumber;
  var _clarifyCalls = 0;

  /// When set, approval answers wait on it before reporting.
  Completer<void>? answerGate;

  /// Every [answerOpenRequest] call: the request id, the answer and the
  /// profile.
  final openAnswers = <(String, OpenRequestAnswer, String?)>[];

  /// The thread each [answerOpenRequest] call named.
  final openAnswerThreads = <String?>[];

  /// Whether each [answerOpenRequest] call was for a request raised as an
  /// event, and the deadline it was given.
  final openAnswerEvents = <bool>[];
  final openAnswerDeadlines = <DateTime?>[];

  /// When set, [answerOpenRequest] waits on it after recording the call.
  Completer<void>? openAnswerGate;

  @override
  Future<bool> answerOpenRequest(
    String requestId,
    OpenRequestAnswer answer, {
    String? threadId,
    String? profile,
    bool raisedAsEvent = false,
    DateTime? deadline,
  }) async {
    if (answerError case final error?) throw error; // ignore: only_throw_errors
    openAnswers.add((requestId, answer, profile));
    openAnswerEvents.add(raisedAsEvent);
    openAnswerDeadlines.add(deadline);
    openAnswerThreads.add(threadId);
    await openAnswerGate?.future;
    return accepts;
  }

  /// What [pendingApprovals] answers for a stored thread id.
  final pendingApprovalsOf = <String, List<ApprovalRequest>>{};

  /// The (thread, profile) pairs [pendingApprovals] was asked about.
  final pendingApprovalsAsked = <(String, String?)>[];

  /// When set, [pendingApprovals] throws it.
  Object? pendingApprovalsError;

  @override
  Future<List<ApprovalRequest>> pendingApprovals({
    required String threadId,
    String? profile,
  }) async {
    pendingApprovalsAsked.add((threadId, profile));
    if (pendingApprovalsError case final error?) {
      throw error; // ignore: only_throw_errors
    }
    return pendingApprovalsOf[threadId] ?? const [];
  }

  @override
  Future<bool> answerApproval(String requestId, String choice) async {
    if (answerError case final error?) throw error; // ignore: only_throw_errors
    await answerGate?.future;
    approvalAnswers.add((requestId, choice));
    return accepts;
  }

  @override
  Future<bool> answerClarify(
    String requestId,
    List<String> values, {
    String? questionId,
    bool multiSelect = false,
  }) async {
    if (answerError case final error?) throw error; // ignore: only_throw_errors
    if (++_clarifyCalls == failClarifyCallNumber) {
      throw Exception('socket closed');
    }
    clarifyAnswers.add((
      requestId: requestId,
      values: values,
      questionId: questionId,
      multiSelect: multiSelect,
    ));
    return accepts;
  }

  final stops = <String>[];

  /// What [stopReply] reports; false means nothing was running.
  bool stopsRunning = true;

  /// Holds a stop response while another reply event arrives.
  Completer<void>? stopGate;

  /// Answers a stop in place of [stopsRunning], per call.
  Future<bool> Function(String threadId)? onStop;

  @override
  Future<bool> stopReply(String threadId, {String? profile}) async {
    if (onStop case final handler?) {
      stops.add(threadId);
      return handler(threadId);
    }
    if (answerError case final error?) throw error; // ignore: only_throw_errors
    stops.add(threadId);
    await stopGate?.future;
    return stopsRunning;
  }

  /// Every [undoLastTurn], as the thread and whether it was a retry.
  final undos = <(String, bool)>[];

  /// What [undoLastTurn] reports; null is a server that cannot undo.
  int? undoRemoved = 2;

  /// Thrown by [undoLastTurn] when set.
  Object? undoError;

  /// Holds [undoLastTurn]'s answer until completed.
  Completer<void>? undoGate;

  @override
  Future<int?> undoLastTurn(
    String threadId, {
    String? profile,
    bool retry = false,
  }) async {
    undos.add((threadId, retry));
    await undoGate?.future;
    if (undoError case final error?) throw error; // ignore: only_throw_errors
    return undoRemoved;
  }

  /// Every [branchThread], as the thread, its profile and the turns dropped.
  final branches = <(String, String?, int)>[];

  /// The idempotency key of every [branchThread], in order.
  final branchKeys = <String?>[];

  /// What [branchSupported] says; a null [branchResult] turns it false, as the
  /// gateway transport does once the server has said it cannot branch.
  @override
  bool? branchSupported;

  /// What [branchThread] answers; null is a server that cannot branch.
  BranchedThread? branchResult = const BranchedThread('branch-1');

  /// Thrown by [branchThread] when set.
  Object? branchError;

  /// Holds [branchThread]'s answer until completed.
  Completer<void>? branchGate;

  @override
  Future<BranchedThread?> branchThread(
    String threadId, {
    String? profile,
    int dropTurns = 0,
    String? idempotencyKey,
  }) async {
    branches.add((threadId, profile, dropTurns));
    branchKeys.add(idempotencyKey);
    await branchGate?.future;
    if (branchError case final error?) throw error; // ignore: only_throw_errors
    branchSupported = branchResult != null;
    return branchResult;
  }

  final skips = <(String, UnsupportedKind)>[];

  @override
  Future<bool> skipUnsupported(String requestId, UnsupportedKind kind) async {
    if (answerError case final error?) throw error; // ignore: only_throw_errors
    skips.add((requestId, kind));
    return accepts;
  }

  final vaultAnswers =
      <
        ({
          String requestId,
          VaultKind kind,
          String identifier,
          String password,
          String code,
        })
      >[];

  @override
  Future<bool> answerVault(
    String requestId,
    VaultKind kind, {
    String identifier = '',
    String password = '',
    String code = '',
  }) async {
    if (answerError case final error?) throw error; // ignore: only_throw_errors
    vaultAnswers.add((
      requestId: requestId,
      kind: kind,
      identifier: identifier,
      password: password,
      code: code,
    ));
    return accepts;
  }

  @override
  Future<void> close() async => closed = true;
}

class FakeSend {
  FakeSend({
    required this.threadId,
    this.profile,
    required this.text,
    this.attachments = const [],
    this.model,
    this.queued = false,
    this.submissionId,
    this.inputId,
    this.workspace,
    this.onSubmitting,
    this.voiceTurn = false,
    this.interrupted = false,
    this.authorize,
  });

  final String? threadId;
  final String? profile;
  final String text;
  final List<OutgoingAttachment> attachments;
  final ModelChoice? model;

  /// Whether the send asked to queue behind a running turn.
  final bool queued;

  /// The ids the send named its admission with, when it named any.
  final String? submissionId;
  final String? inputId;

  /// The folder picked for a new chat, when the send carried one.
  final WorkspaceChoice? workspace;
  final _events = StreamController<ChatEvent>();

  /// The callback the send was given, for a test to run where the real
  /// transport would, just before `prompt.submit`.
  final void Function()? onSubmitting;

  /// Whether the send is a spoken turn of a call, and whether it says the user
  /// cut off the reply before it.
  final bool voiceTurn;
  final bool interrupted;

  /// The send's own still-wanted check, which a test reads like the real
  /// transport does right before `prompt.submit`.
  final bool Function()? authorize;

  /// Plays what the real transport does when the session is open: asks
  /// [authorize] (a no ends the stream with [PromptNotSent], nothing written)
  /// and then runs [onSubmitting], and returns whether the prompt was written.
  bool submit() {
    if (authorize != null && !authorize!()) {
      _events.addError(const PromptNotSent());
      return false;
    }
    onSubmitting?.call();
    return true;
  }

  void emit(ChatEvent event) => _events.add(event);

  /// Ends the stream with an error, like a dropped connection.
  void fail([Object error = 'connection lost']) => _events.addError(error);

  /// Ends the stream without an error.
  void finish() => _events.close();

  /// Completes when the listener receives the stream's done event.
  Future<void> get done => _events.done;
}

/// The turns Hermes chains on its own, fed by hand.
class FakeFollowUps {
  FakeFollowUps() {
    _events.onListen = () => _listened = true;
  }

  final _events = StreamController<ChatEvent>();
  var _listened = false;

  void emit(ChatEvent event) => _events.add(event);

  void fail([Object error = 'connection lost']) => _events.addError(error);

  void finish() => _events.close();

  /// Whether the screen is still listening.
  bool get hasListener => _events.hasListener;
}

/// One call the fake received for [AgentWorkTransport].
class FakeAgentCall {
  FakeAgentCall(this.threadId, this.profile, this.method, this.params);
  final String threadId;
  final String? profile;
  final String method;
  final Map<String, Object?> params;
}
