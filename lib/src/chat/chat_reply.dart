import 'chat_models.dart';
import 'chat_transport.dart';
import 'gateway/gateway_rpc_client.dart'
    show
        GatewayConnectionClosed,
        GatewayReplyUnconfirmed,
        GatewayRpcException,
        GatewaySessionGone,
        GatewayTurnEnded;

const kReplyStoppedMessage = 'Stopped.';

/// Folds a transport event into the assistant message it belongs to. Thread
/// events concern the thread, not the reply, and are left to the caller.
void applyReplyEvent(ChatMessage reply, ChatEvent event) {
  // An event that reaches the reply came over a connection that works: the
  // loss it was reconnecting from is over, whatever the event says.
  reply.reconnecting = false;
  reply.reconnectIdle = false;
  switch (event) {
    case ReplyDelta(:final text):
      reply.reasoningActive = false;
      reply.activity = null;
      reply.content += text;
      reply.status = MessageStatus.streaming;
    case ReplyCheckpoint(:final text, :final alreadyStreamed):
      reply.reasoningActive = false;
      reply.activity = null;
      if (text.isEmpty) return;
      if (!alreadyStreamed) {
        // Text that never streamed is new: what did stream is kept as its own
        // segment, and this one follows it.
        _seal(reply, reply.content);
        reply.content = '';
        _seal(reply, text);
        return;
      }
      final sealed = reply.sealedProse;
      if (reply.content.isEmpty &&
          sealed.isNotEmpty &&
          sealed.last.awaitingCheckpoint) {
        // The text was sealed when a tool call began; this is its final form.
        // It stays marked until the call starts, so the reasoning fallback
        // Hermes repeats it in is still kept out.
        reply.sealedProse = [...sealed]
          ..last = SealedProse(
            text,
            beforeToolCall: sealed.last.beforeToolCall,
            awaitingCheckpoint: true,
            streamed: sealed.last.streamed ?? sealed.last.text,
          );
        return;
      }
      _seal(
        reply,
        text,
        streamed: reply.content.isEmpty || reply.content == text
            ? null
            : reply.content,
      );
      reply.content = '';
    case ReasoningUpdated(:final text, fallback: false):
      reply.activity = null;
      reply.reasoning += text;
      if (text.isNotEmpty) reply.reasoningActive = true;
    case ReasoningUpdated(:final text, fallback: true):
      reply.activity = null;
      if (reply.reasoning.isEmpty && !_wroteSinceLastToolCall(reply)) {
        reply.reasoning = text;
        if (text.isNotEmpty) reply.reasoningActive = true;
      }
    case ToolPreparing(:final name):
      reply.reasoningActive = false;
      reply.activity = null;
      _seal(reply, reply.content, awaitingCheckpoint: true);
      reply.content = '';
      reply.toolCalls = [
        ...reply.toolCalls,
        ToolCall(
          name: name,
          summary: '',
          status: ToolCallStatus.running,
          reasoning: reply.reasoning,
          preparing: true,
        ),
      ];
      reply.reasoning = '';
    case ToolStarted(
      :final id,
      :final name,
      :final summary,
      :final args,
      :final runtimeId,
      :final labels,
    ):
      reply.reasoningActive = false;
      reply.activity = null;
      _closeCheckpoint(reply);
      _seal(reply, reply.content);
      reply.content = '';
      final prepared = reply.toolCalls.indexWhere(
        (c) => c.preparing && c.name == name,
      );
      if (prepared >= 0) {
        // Calls run in the order the model wrote them, so one written before
        // this that never started ran without reporting (Hermes runs some
        // agent-level tools that way).
        _settleUnreported(reply, before: prepared);
        final call = reply.toolCalls[prepared];
        reply.toolCalls = [...reply.toolCalls]
          ..[prepared] = call.copyWith(
            id: id,
            runtimeId: runtimeId,
            summary: summary,
            args: args,
            reasoning: call.reasoning + reply.reasoning,
            preparing: false,
            startedAt: DateTime.now(),
            labels: labels,
          );
      } else {
        _settleUnreported(reply, before: reply.toolCalls.length);
        reply.toolCalls = [
          ...reply.toolCalls,
          ToolCall(
            id: id,
            runtimeId: runtimeId,
            name: name,
            summary: summary,
            args: args,
            status: ToolCallStatus.running,
            reasoning: reply.reasoning,
            startedAt: DateTime.now(),
            labels: labels,
          ),
        ];
      }
      reply.reasoning = '';
    case ToolFinished():
      reply.reasoningActive = false;
      reply.activity = null;
      _closeCheckpoint(reply);
      _settleTool(reply, event);
    case SubagentUpdated(:final subagent):
      _upsertSubagent(reply, subagent);
    case ApprovalRequested(:final request):
      final call = _callAwaiting(reply, request);
      _addInputRequest(
        reply,
        call == null ? request : request.forToolCall(call),
      );
    case ClarifyRequested(:final request):
      _addInputRequest(reply, request);
    case VaultRequested(:final request):
      _addInputRequest(reply, request);
    case UnsupportedRequested(:final request):
      _addInputRequest(reply, request);
    case InputRequestExpired(:final requestId):
      expireInputRequests(reply, requestId: requestId);
    case ReplyCompleted(
      :final text,
      :final failed,
      :final stopped,
      :final previewed,
      :final reused,
      :final partial,
      :final error,
      :final reasoning,
    ):
      // A completion is the final word: it supersedes a held error and a
      // settle without a completion.
      reply.reasoningActive = false;
      reply.activity = null;
      reply.pendingError = null;
      reply.errorEventSeen = false;
      reply.settledWithoutCompletion = false;
      reply.lateCompletionExpected = false;
      reply.loss = null;
      // The server ended the turn itself: nothing of it runs any more. A
      // completion that did not fail is also the final word on an earlier
      // failure of this reply: the note it left goes with it.
      reply.serverMayRun = false;
      if (failed) {
        if (partial) {
          // The text is what streamed before the failure: it stays, and the
          // explanation is the error, not the text.
          if (text.isNotEmpty) reply.content = text;
          _markFailed(reply, error: error, serverReported: true);
          return;
        }
        _markFailed(reply, error: text, serverReported: true);
        return;
      }
      reply.error = null;
      reply.failure = null;
      final alreadyShown =
          (previewed || reused) && _isSealedOrStreamed(reply, text);
      if (text.isNotEmpty && !alreadyShown) reply.content = text;
      // Reasoning that never streamed (display.show_reasoning off, or a
      // provider that only reports it at the end) still comes with the
      // completion, as it does in the stored history.
      if (reasoning.trim().isNotEmpty &&
          reply.reasoning.isEmpty &&
          !reply.toolCalls.any((call) => call.reasoning.isNotEmpty)) {
        _placeCompletionReasoning(reply, reasoning.trim());
      }
      // A model that stops without writing text gets its reasoning returned
      // as the answer, which Hermes stores as reasoning only.
      if (reply.reasoning.isNotEmpty &&
          reply.content.trim() == reply.reasoning.trim()) {
        reply.content = '';
      }
      reply.stopped = stopped && reply.content.isNotEmpty;
      if (stopped && reply.content.isEmpty) {
        reply.content = kReplyStoppedMessage;
      }
      reply.status = MessageStatus.sent;
      _finish(reply);
      _settleRunningTools(
        reply,
        stopped ? ToolCallStatus.cancelled : ToolCallStatus.completed,
      );
      expireInputRequests(reply);
    case ReplyErrored(:final message):
      reply.reasoningActive = false;
      // Held: Hermes often follows an error with a completion that explains
      // it better, so it is shown only if the turn settles without one.
      reply.pendingError = message;
      reply.errorEventSeen = true;
      reply.activity = null;
    case SessionInfo(:final running):
      // Only a settle changes the reply. A re-keyed id is the controller's.
      if (running != false || !reply.isPending) return;
      reply.reasoningActive = false;
      final held = reply.pendingError;
      if (held != null) {
        reply.pendingError = null;
        reply.errorEventSeen = false;
        _markFailed(reply, error: held, serverReported: true);
        return;
      }
      reply.activity = null;
      reply.status = MessageStatus.sent;
      _finish(reply);
      reply.settledWithoutCompletion = true;
      _settleRunningTools(reply, ToolCallStatus.completed);
      expireInputRequests(reply);
    case ReplyStatus(:final text, :final kind):
      reply.activity = text.isEmpty ? null : text;
      reply.activityKind = kind;
    case ReplyRebuilt(:final text, :final continued):
      reply.reasoningActive = false;
      reply.activity = null;
      if (continued) {
        // The process that ran these calls is gone: they never report an end,
        // and the re-run starts its text over.
        _settleRunningTools(reply, ToolCallStatus.cancelled);
        reply.content = '';
        reply.reasoning = '';
        return;
      }
      reply.content = _unsealed(reply, text);
      if (text.isNotEmpty && reply.status == MessageStatus.thinking) {
        reply.status = MessageStatus.streaming;
      }
    case InputRequestsCancelled(:final requestIds):
      if (requestIds.isEmpty) {
        expireInputRequests(reply);
      } else {
        for (final id in requestIds) {
          expireInputRequests(reply, requestId: id);
        }
      }
    case ReviewSummarized(:final items):
      reply.reviewNotes = {...reply.reviewNotes, ...items}.toList();
    case ConnectorOperationReceived() ||
        BillingVerificationReceived() ||
        MessageReactionsUpdated() ||
        SessionAcknowledgementReported() ||
        SideResultReceived() ||
        MoaUpdated() ||
        ProcessOutputReceived() ||
        SessionUsageUpdated() ||
        ReplyStarted() ||
        TodoUpdated() ||
        SessionControlUpdated() ||
        SessionControlUnavailable() ||
        SessionWaitUpdated() ||
        ContextCompacted() ||
        SessionReclaimed() ||
        SessionResumeProgress() ||
        WarningScopeDiscarded() ||
        ToolRiskFlagged() ||
        NoticeShown() ||
        NoticeCleared() ||
        ThreadBound() ||
        WorkspaceBound() ||
        ThreadTitled() ||
        PromptFolded() ||
        PromptAcknowledged() ||
        PromptAccepted() ||
        UnsolicitedEvent() ||
        ToolProgressUpdated() ||
        ThreadNeedsRefetch():
      break;
  }
}

/// The part of [rebuilt] that [reply] has not sealed yet. Hermes' snapshot of
/// a running turn joins every delta, including the text already sealed before
/// a tool call, so each sealed segment is skipped where it sits in the
/// snapshot, in order. A segment the snapshot does not hold (a checkpoint
/// that never streamed) is left out of the search, and when none is found the
/// snapshot is kept whole: a repeat is better than a loss. A segment a
/// checkpoint rewrote is searched in both forms, as it streamed and as it was
/// rewritten, and the earlier match is the one skipped.
String _unsealed(ChatMessage reply, String rebuilt) {
  var from = 0;
  for (final segment in reply.sealedProse) {
    // The earlier match wins, the longer one on a tie, so a streamed form that
    // is a prefix of the sealed text leaves nothing of it behind.
    var best = -1;
    var length = 0;
    for (final text in [?segment.streamed, segment.text]) {
      if (text.isEmpty) continue;
      final at = rebuilt.indexOf(text, from);
      if (at < 0) continue;
      if (best < 0 || at < best || (at == best && text.length > length)) {
        best = at;
        length = text.length;
      }
    }
    if (best >= 0) from = best + length;
  }
  return rebuilt.substring(from);
}

/// Whether a previewed or reused completion's [text] is already on screen:
/// the text streamed since the last seal, or the text last sealed.
bool _isSealedOrStreamed(ChatMessage reply, String text) {
  if (text.isEmpty) return true;
  if (text == reply.content) return true;
  final sealed = reply.sealedProse;
  return sealed.isNotEmpty && sealed.last.text == text;
}

/// Whether [error] says only that the connection was lost, so the server may
/// still be running the turn: a closed or unreachable gateway. Not a session
/// the server no longer has ([GatewaySessionGone]) nor a turn it ended without
/// a reply ([GatewayTurnEnded]), and not an answer it gave. A send that
/// reported its step ([SendFailure]) is read through its cause, and only once
/// the prompt was submitted: before that the server may not have the prompt at
/// all.
bool isConnectionLost(Object? error) {
  if (error is SendFailure) {
    return error.step == SendStep.reply && isConnectionLost(error.cause);
  }
  return error is GatewayConnectionClosed &&
      error is! GatewaySessionGone &&
      error is! GatewayTurnEnded &&
      error is! GatewayReplyUnconfirmed;
}

/// What [error] says about a reply whose turn the server no longer has, or null
/// when it says nothing of the kind: a session the server does not have, a turn
/// found over after a restart with nothing to show, or a server that could not
/// be made to say. A [SendFailure] is read through its cause once the prompt
/// was submitted.
ReplyLoss? replyLossOf(Object? error) => switch (error) {
  SendFailure(:final step, :final cause) =>
    step == SendStep.reply ? replyLossOf(cause) : null,
  GatewaySessionGone(:final restarted) =>
    restarted ? ReplyLoss.restarted : ReplyLoss.notOnServer,
  GatewayTurnEnded(restarted: true) => ReplyLoss.restarted,
  GatewayReplyUnconfirmed() => ReplyLoss.unconfirmed,
  _ => null,
};

/// Stamps the moment a reply settled, the first time it settles. The action
/// row shows that time, so a live reply keeps the time it ended at after it is
/// read from history (which shows the stored row's time).
void _finish(ChatMessage reply) {
  reply.finishedAt ??= DateTime.now();
}

/// Settles [reply] because the server no longer has its turn or could not say
/// how it ended ([loss]). The text it had stays. Calls still running are
/// settled by that, as not finished: this is the only thing known of them, and
/// not a failure of theirs. Nothing is announced as an error text: the note
/// says what happened.
void settleLost(ChatMessage reply, ReplyLoss loss) {
  reply.pendingError = null;
  reply.errorEventSeen = false;
  reply.reasoningActive = false;
  reply.activity = null;
  reply.reconnecting = false;
  reply.reconnectIdle = false;
  reply.error = null;
  reply.failure = null;
  reply.loss = loss;
  reply.lateCompletionExpected = false;
  // A server that could not say may well be running the turn.
  reply.serverMayRun = loss == ReplyLoss.unconfirmed;
  reply.status = MessageStatus.error;
  _finish(reply);
  _settleRunningTools(reply, ToolCallStatus.cancelled);
  expireInputRequests(reply);
}

/// Puts [reply] into the state of a turn whose connection was lost: it stays
/// pending, keeps its text and its running tool calls as they are (the client
/// never marks a call failed because its own connection dropped), shows no
/// error, and is picked up again when the connection can be had. A repeat
/// while it already is in that state counts as the same loss.
void markReconnecting(ChatMessage reply) {
  if (reply.reconnecting || !reply.isPending) return;
  reply.reconnecting = true;
  reply.reconnectIdle = false;
  reply.reconnectEpisodes++;
  reply.reasoningActive = false;
  reply.activity = null;
}

/// Whether the server may still be running the turn of a reply that ended with
/// [error]: the end came from a closed or unreachable gateway, or from a server
/// that could not be made to say, not from an answer of the server's. A
/// refusal, a missing profile and a bad attachment are answers (or never
/// reached the turn), a turn the server says it no longer has is over, and a
/// send that failed before the prompt was submitted never gave the server a
/// turn. The gateway wraps every connection failure in a
/// [GatewayConnectionClosed]; an error of any other kind says nothing about the
/// connection. A turn that may still run leaves the reply saying so rather than
/// inviting a retry the server would refuse.
bool serverMayStillRun(Object? error) => switch (error) {
  // Once `prompt.submit` was written the server may have the prompt, whether
  // or not it answered; before that it certainly has nothing.
  SendFailure(:final step, :final cause) =>
    step.index >= SendStep.submit.index && serverMayStillRun(cause),
  GatewaySessionGone() => false,
  GatewayTurnEnded(restarted: true) => false,
  GatewayConnectionClosed() => true,
  _ => false,
};

/// Whether [error] is a refusal the server gave, read through the step it came
/// at.
bool _answeredByServer(Object? error) => switch (error) {
  SendFailure(:final cause) => _answeredByServer(cause),
  GatewayRpcException() => true,
  _ => false,
};

/// Ends [reply] after the stream broke, keeping whatever had streamed. [error]
/// is what broke it, when known: it decides the explanation shown. An error
/// the server reported before the stream broke explains it better than the
/// generic message. Running tool calls are marked failed only when the server
/// reported the failure; a connection the client lost says nothing of them, so
/// they are settled as not finished.
void failReply(ChatMessage reply, [Object? error]) {
  final held = reply.pendingError;
  reply.pendingError = null;
  reply.errorEventSeen = false;
  final reported = held != null && held.isNotEmpty;
  _markFailed(
    reply,
    error: reported
        ? held
        : switch (error) {
            AttachmentException(:final message) => message,
            _ => null,
          },
    failure: error is ProfileUnavailableException
        ? ReplyFailure.profileUnavailable
        : ReplyFailure.generic,
    serverReported: reported || _answeredByServer(error),
    mayRun: !reported && serverMayStillRun(error),
  );
  // A stream that ended without a word, whether an error event was held or
  // not, may still be followed by the turn's completion: only that kind of
  // failure is reconciled by one.
  reply.lateCompletionExpected = error == null;
}

/// Closes off [text] as its own segment, ahead of whatever tool calls have
/// started so far, so it renders where it was actually written instead of
/// always after every tool call the reply ever makes.
void _seal(
  ChatMessage reply,
  String text, {
  bool awaitingCheckpoint = false,
  String? streamed,
}) {
  if (text.isEmpty) return;
  reply.sealedProse = [
    ...reply.sealedProse,
    SealedProse(
      text,
      beforeToolCall: reply.toolCalls.length,
      awaitingCheckpoint: awaitingCheckpoint,
      streamed: streamed,
    ),
  ];
}

/// Once a tool runs, a checkpoint can no longer be for text sealed before it.
void _closeCheckpoint(ChatMessage reply) {
  final sealed = reply.sealedProse;
  if (sealed.isEmpty || !sealed.last.awaitingCheckpoint) return;
  reply.sealedProse = [...sealed]
    ..last = SealedProse(
      sealed.last.text,
      beforeToolCall: sealed.last.beforeToolCall,
      streamed: sealed.last.streamed,
    );
}

/// Ends the calls before [before] that the model wrote but that never
/// reported a start: they ran unreported, so they read as done.
void _settleUnreported(ChatMessage reply, {required int before}) {
  reply.toolCalls = [
    for (final (i, call) in reply.toolCalls.indexed)
      i < before && call.preparing
          ? call.copyWith(status: ToolCallStatus.completed, preparing: false)
          : call,
  ];
}

/// Whether reply text streamed since the last tool call started, still
/// being written or already sealed by a checkpoint.
/// Hermes sends the turn's latest reasoning, which most providers attach to
/// the step that called tools and leave off the final answer. So on a turn
/// with tool calls it goes above the last step's calls (those after the last
/// prose the model wrote between them), where the stored history puts it.
void _placeCompletionReasoning(ChatMessage reply, String reasoning) {
  final calls = reply.toolCalls;
  if (calls.isEmpty) {
    reply.reasoning = reasoning;
    return;
  }
  var start = calls.length - 1;
  while (start > 0 &&
      !reply.sealedProse.any((p) => p.beforeToolCall == start)) {
    start--;
  }
  reply.toolCalls = [...calls]
    ..[start] = calls[start].copyWith(reasoning: reasoning);
}

bool _wroteSinceLastToolCall(ChatMessage reply) =>
    reply.content.isNotEmpty ||
    reply.sealedProse.any(
      // Text sealed as the model began a call it has not run yet still
      // counts: the call has not started.
      (p) => p.beforeToolCall == reply.toolCalls.length || p.awaitingCheckpoint,
    );

/// Adds [request] where the reply is now, after the tool calls started and
/// the text sealed so far, so what the reply does after it renders below its
/// card.
void _addInputRequest(ChatMessage reply, InputRequest request) {
  // The server asks again for a request still open after a reconnect: the card
  // the reply already shows is refreshed, not shown twice.
  final shown = reply.inputRequests.indexWhere(
    (r) =>
        r.requestId == request.requestId &&
        r.status == InputRequestStatus.pending,
  );
  if (shown >= 0) {
    reply.inputRequests = [...reply.inputRequests]..[shown] = request;
    return;
  }
  reply.inputRequests = [...reply.inputRequests, request];
  reply.inputRequestSlots = {
    request.requestId: (
      toolCalls: reply.toolCalls.length,
      sealed: reply.sealedProse.length,
    ),
    ...reply.inputRequestSlots,
  };
}

/// Ends [reply] as failed. [error] is the server's own explanation, if any;
/// without it the widget layer words [failure]. Running calls are marked
/// failed only when [serverReported]: otherwise nothing is known of them but
/// that they did not report an end. [mayRun] says the server may still be
/// running the turn (see [ChatMessage.serverMayRun]).
void _markFailed(
  ChatMessage reply, {
  String? error,
  ReplyFailure failure = ReplyFailure.generic,
  required bool serverReported,
  bool mayRun = false,
}) {
  reply.reasoningActive = false;
  reply.reconnecting = false;
  reply.reconnectIdle = false;
  reply.error = error == null || error.isEmpty ? null : error;
  reply.failure = reply.error == null ? failure : null;
  reply.loss = null;
  reply.serverMayRun = mayRun;
  reply.status = MessageStatus.error;
  _finish(reply);
  _settleRunningTools(
    reply,
    serverReported ? ToolCallStatus.error : ToolCallStatus.cancelled,
  );
  expireInputRequests(reply);
}

/// Finishes the running call [event] names: by id when Hermes sent one,
/// else the earliest running call of that name.
void _settleTool(ChatMessage reply, ToolFinished event) {
  bool running(ToolCall c) =>
      c.status == ToolCallStatus.running && !c.preparing;
  var i = event.id.isEmpty
      ? -1
      : reply.toolCalls.indexWhere((c) => running(c) && c.id == event.id);
  // A settle rebuilt from history names its call by id alone (see
  // [ToolFinished.byIdOnly]): a same-named call still running is another one.
  if (i < 0 && !event.byIdOnly) {
    i = reply.toolCalls.indexWhere((c) => running(c) && c.name == event.name);
  }
  if (i < 0) return;
  final call = reply.toolCalls[i];
  reply.toolCalls = [...reply.toolCalls]
    ..[i] = call.copyWith(
      status: event.interrupted
          ? ToolCallStatus.cancelled
          : event.failed
          ? ToolCallStatus.error
          : event.warning
          ? ToolCallStatus.warning
          : ToolCallStatus.completed,
      result: event.result,
      resultData: event.resultData,
      diff: event.diff,
      duration: event.duration ?? _ranFor(call),
      labels: event.labels.isEmpty ? null : event.labels,
    );
}

/// Ends every call still running. One that never reported a start either
/// ran unreported, when the reply ended normally, or never ran, when it was
/// stopped or failed.
void _settleRunningTools(ChatMessage reply, ToolCallStatus status) {
  reply.toolCalls = [
    for (final call in reply.toolCalls)
      if (call.status != ToolCallStatus.running)
        call
      else if (call.preparing)
        call.copyWith(
          status: status == ToolCallStatus.completed
              ? ToolCallStatus.completed
              : ToolCallStatus.cancelled,
          preparing: false,
        )
      else
        call.copyWith(status: status, duration: _ranFor(call)),
  ];
}

Duration? _ranFor(ToolCall call) {
  final startedAt = call.startedAt;
  return startedAt == null ? null : DateTime.now().difference(startedAt);
}

/// The running call [request] holds up: the latest one of the tool it names,
/// or, when it names none, the only call running. Null when that cannot be
/// told.
int? _callAwaiting(ChatMessage reply, ApprovalRequest request) {
  final running = [
    for (final (i, c) in reply.toolCalls.indexed)
      if (c.status == ToolCallStatus.running && !c.preparing) (i, c),
  ];
  if (request.toolName.isNotEmpty) {
    final named = running.where((e) => e.$2.name == request.toolName);
    return named.isEmpty ? null : named.last.$1;
  }
  return running.length == 1 ? running.single.$1 : null;
}

void recordApproval(ChatMessage reply, String requestId, String choice) =>
    _editPending(
      reply,
      requestId,
      (r) => r is ApprovalRequest ? r.answered(choice) : r,
    );

void recordClarifyAnswers(
  ChatMessage reply,
  String requestId,
  Map<String, List<String>> answers,
) => _editPending(
  reply,
  requestId,
  (r) => r is ClarifyRequest ? r.answeredWith(answers) : r,
);

void recordSkipped(ChatMessage reply, String requestId) => _editPending(
  reply,
  requestId,
  (r) =>
      r is UnsupportedRequest ? r.withStatus(InputRequestStatus.answered) : r,
);

/// Inserts or refreshes the subagent the event names, keeping the spawn
/// order and what earlier frames of the same child already knew: a later
/// frame often omits fields the spawn frame carried.
void _upsertSubagent(ChatMessage reply, Subagent subagent) {
  final i = reply.subagents.indexWhere((s) => s.id == subagent.id);
  if (i < 0) {
    reply.subagents = [...reply.subagents, subagent];
    return;
  }
  reply.subagents = [...reply.subagents]
    ..[i] = reply.subagents[i].copyWith(
      parentId: subagent.parentId,
      depth: subagent.depth == 0 ? null : subagent.depth,
      index: subagent.index == 0 ? null : subagent.index,
      count: subagent.count == 1 ? null : subagent.count,
      status: subagent.status == SubagentStatus.running
          ? null
          : subagent.status,
      toolCount: subagent.toolCount,
      lastTool: subagent.lastTool,
      lastToolPreview: subagent.lastToolPreview,
      summary: subagent.summary,
      duration: subagent.duration,
      model: subagent.model,
      childSessionId: subagent.childSessionId,
      startedAt: subagent.startedAt,
    );
}

/// Records a vault answer. Only the identifier is kept — a username is not
/// itself a secret — while the password and the one-time code travelled only
/// in the answer frame.
void recordVaultAnswered(
  ChatMessage reply,
  String requestId, {
  String? identifier,
}) => _editPending(
  reply,
  requestId,
  (r) => r is VaultRequest ? r.answered(identifier: identifier) : r,
);

/// Declines a vault prompt: no value goes out, and the card says so.
void recordVaultDeclined(ChatMessage reply, String requestId) => _editPending(
  reply,
  requestId,
  (r) => r is VaultRequest ? r.answered(provided: false) : r,
);

/// Ends the pending requests of [reply], or only [requestId] when given.
void expireInputRequests(ChatMessage reply, {String? requestId}) =>
    _editPending(
      reply,
      requestId,
      (r) => r.withStatus(InputRequestStatus.expired),
    );

void _editPending(
  ChatMessage reply,
  String? requestId,
  InputRequest Function(InputRequest) edit,
) {
  reply.inputRequests = [
    for (final r in reply.inputRequests)
      r.status == InputRequestStatus.pending &&
              (requestId == null || r.requestId == requestId)
          ? edit(r)
          : r,
  ];
}
