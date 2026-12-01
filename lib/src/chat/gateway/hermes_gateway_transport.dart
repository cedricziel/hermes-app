import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:dart_otel_instrumentation_messaging/dart_otel_instrumentation_messaging.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;
import 'package:stream_channel/stream_channel.dart';

import '../../api/session_source.dart';
import '../../models/model_provider_option.dart';
import '../../telemetry/diagnosis_buckets.dart';
import '../../workspaces/workspace_models.dart';
import '../chat_models.dart';
import '../checkpoints/checkpoint_models.dart';
import '../checkpoints/checkpoints_transport.dart';
import '../context/context_models.dart';
import '../chat_transport.dart';
import '../chat_session_state.dart';
import '../owned_session_transport.dart';
import '../gateway_connection_transport.dart';
import '../connector_operation_transport.dart';
import '../connector_operation_state.dart';
import '../billing_verification_transport.dart';
import '../agent_work_transport.dart';
import '../report_chat_bug.dart';
import '../slash_command.dart';
import '../tool_result.dart';
import 'cancel_aware_stream.dart';
import 'gateway_event_mapper.dart';
import 'gateway_replay.dart';
import 'gateway_rpc_client.dart';
import 'reconnect_diagnosis.dart';
import 'ticket_mint_gate.dart';
import 'unmapped_events.dart';

part 'hermes_gateway_transport_helpers.dart';
part 'hermes_gateway_transport_owned_sessions.dart';
part 'hermes_gateway_transport_commands.dart';
part 'hermes_gateway_transport_sending.dart';
part 'hermes_gateway_transport_turns.dart';
part 'hermes_gateway_transport_reconnect.dart';
part 'hermes_gateway_transport_follow_ups.dart';
part 'hermes_gateway_transport_requests.dart';
part 'hermes_gateway_transport_branching.dart';
part 'hermes_gateway_transport_agent_work.dart';
part 'hermes_gateway_transport_checkpoints.dart';
part 'hermes_gateway_transport_connection.dart';

/// Opens the dashboard's `/api/ws` socket, credentials included.
typedef GatewayConnect = Future<StreamChannel<String>> Function();

/// The server-to-client request methods the app answers. The gateway sends
/// many more (vault prompts, desktop bridges); those are refused at once.
const handledServerRequests = {
  'approval',
  'clarify',
  'sudo',
  'secret',
  'vault.save_login',
  'vault.unlock_prompt',
  'vault.code',
};

/// Server requests that reach only the connection that caused them and carry
/// no session, so no other client can answer them. With no handler registered
/// (see [HermesGatewayTransport.registerServerRequestHandler]) they are refused
/// at once, whatever their session; the server would otherwise wait out its
/// own timeout.
final registrableServerRequests = <String>{
  'display.install.sudo',
  ...desktopBridgeMethods,
};

/// Answers a server request of a registered method with its result, or throws
/// a [GatewayRpcException] to refuse it with that error. [connection] is the
/// socket it arrived on (see `GatewayConnectionTransport.gatewayConnection`).
/// Any other throw answers an internal error without its message.
typedef ServerRequestHandler = Future<Map<String, Object?>> Function(
  GatewayServerRequest request,
  Object connection,
);

/// What a registration wants remembered with each answer it gives, such as
/// the expiry generation that authorized it, for a later replay to check.
typedef ServerRequestStamp = Object? Function();

/// Whether a cached bridge answer may still be released. A replay on a new
/// socket asks this before it resends window metadata: the chat, the surface
/// and the authorization may have changed while the answer was held. [stamp]
/// is what [ServerRequestStamp] returned when the answer was made.
typedef ServerRequestStillApplies = bool Function(
  GatewayServerRequest request,
  Object? stamp,
);

/// What `image.attach_bytes` answers for a file that is not an image type it
/// knows.
const _unsupportedImage = 4016;

/// How many reconnect attempts follow a drop before the reply gives up.
const _maxReconnectAttempts = 5;

/// How long a reconnect keeps trying while no attempt has been answered by the
/// server (no network yet, a socket that opens and stays silent). Such attempts
/// do not use up [_maxReconnectAttempts] or [_reconnectBudget]; those count from
/// the first answer. The window starts over each time the app asks the
/// connection again (`checkConnection`, on coming to the front).
const _defaultReconnectWindow = Duration(seconds: 60);

/// The longest wait between two attempts that the server never answered.
const _unansweredBackoffCap = Duration(seconds: 5);

/// A backstop on unanswered attempts in one reconnect, so a sleep that returns
/// at once cannot spin.
const _maxUnansweredAttempts = 100;

/// How many times a send opens its socket and session before it fails.
const _sendOpenAttempts = 3;

/// How long one reconnect may take, from the drop, before the reply gives up.
const _reconnectBudget = Duration(seconds: 60);

/// How many times one reply may reconnect in all. Each drop gets its own
/// attempts and budget, so a socket that keeps dropping right after it
/// resumes would otherwise never run out.
const _maxReplyReconnects = 5;

Future<void> _delay(Duration delay) => Future<void>.delayed(delay);

/// The fewest characters (whitespace trimmed) of parked deltas that a resume
/// snapshot's text must end with for the deltas to be taken as held by it.
const _minHeldRun = 8;

/// What a send shows while Hermes finishes the turn it began before the app
/// came back, ahead of the prompt the user sent.
const _finishingInterruptedTurn = 'Hermes is finishing the interrupted turn…';

/// The `session.active_list` statuses of a session that still runs a turn.
const _liveStatuses = {
  'starting',
  'waiting',
  'working',
  'streaming',
  'resuming',
};

/// The code a session-scoped call answers for a runtime session the server does
/// not have (reaped after its grace, or lost to a restart).
const _sessionNotFound = 4001;

/// What `session.active_list` says of a reply's session when it is asked about.
enum _Probe { running, over, refused, closed }

/// How many probes in a row may be refused or unreadable before a silent reply
/// is given up on as unconfirmed. At the default probe interval that is three
/// minutes of a server that answers nothing useful.
const _maxRefusedProbes = 4;

/// A stored session ID qualified by its explicit owning profile.
typedef _ThreadOwner = (String?, String);

/// A chat event, and whether it came from a server-to-client request.
typedef _Incoming = (ChatEvent event, bool serverRequest);

/// [ChatTransport] over the dashboard's JSON-RPC gateway: `session.create` or
/// `session.resume`, then `prompt.submit`, whose reply arrives as events.
class HermesGatewayTransport
    implements
        ChatTransport,
        PromptAcknowledgement,
        GatewayRequester,
        OwnedSessionTransport,
        ConnectorOperationTransport,
        GatewayConnectionTransport,
        QueueSubmissionTransport,
        BillingVerificationTransport,
        AgentWorkTransport,
        CheckpointsTransport,
        ContextTransport {
  HermesGatewayTransport({
    required this._connect,
    this._telemetry,
    this._events = noopAppEventLogger,
    this.requestTimeout = const Duration(seconds: 30),
    this.probeTimeout = const Duration(seconds: 10),
    this.reattachTimeout = const Duration(seconds: 20),
    this.reconnectWindow = _defaultReconnectWindow,
    this.connectTimeout = const Duration(seconds: 15),
    this.silenceProbe = const Duration(seconds: 45),
    this.readTimeout = const Duration(seconds: 10),
    this.longTimeout = const Duration(seconds: 90),
    this.showReasoning,
    this.reasoningTimeout = const Duration(seconds: 5),
    Random? random,
    this._sleep = _delay,
  }) : _random = random ?? Random();

  var _promptAccepted = false;

  @override
  bool get promptAccepted => _promptAccepted;

  /// Jitters the delay before each reconnect attempt. Tests inject a fixed one.
  final Random _random;

  /// Waits out the delay before a reconnect attempt. Tests inject a recorder.
  final Future<void> Function(Duration delay) _sleep;

  /// Replays what a dropped socket missed, per runtime session.
  final _ledger = ReplayLedger();

  /// How long opening a session or submitting a prompt may go unanswered
  /// before the connection is given up on.
  final Duration requestTimeout;

  /// How long a call of a reconnect (`session.resume`, `session.events.since`)
  /// may go unanswered before its socket is dropped and a new one is tried.
  final Duration reattachTimeout;

  /// How long a reconnect keeps trying while the server has not answered (see
  /// [_defaultReconnectWindow]). Tests shorten it.
  final Duration reconnectWindow;

  /// How long a checkpoint or context read may go unanswered; the connection
  /// stays open.
  final Duration readTimeout;

  /// How long a checkpoint diff, a restore or a compress may go unanswered
  /// before it is reported as possibly done.
  final Duration longTimeout;

  /// How long the billing step-up may go unanswered: a device flow, answered
  /// when the user has finished in the browser, so it outlasts [longTimeout]
  /// by minutes (a device code lives about as long).
  static const billingStepUpTimeout = Duration(minutes: 15);

  /// How long a connection may take to answer [checkConnection].
  final Duration probeTimeout;

  /// How long opening the socket may take before it is given up on, so a
  /// server that never answers the upgrade does not outlast the OS connect
  /// timeout for every send waiting on it.
  final Duration connectTimeout;

  /// How long a reply in flight may go without a frame of its session before
  /// `session.active_list` is asked whether the turn still runs.
  final Duration silenceProbe;

  /// Whether the app wants the model's reasoning shown, as its setting says,
  /// or null to leave the profile's display setting alone. Read at every send
  /// (as a future, so a save still landing or a switch flipped in another
  /// window is seen), and applied with `config.set key=reasoning` (Hermes' own
  /// `/reasoning show|hide`): one write per runtime session and connection, and
  /// again when the choice changes.
  final Future<bool> Function()? showReasoning;

  /// How long asking for the reasoning display may take before the send goes
  /// on without it: a reply that waits on a display setting would delay its
  /// prompt for a server that does not answer.
  final Duration reasoningTimeout;

  /// The value the transport last settled for a (runtime session, connection),
  /// so a send repeats it only when the choice changed, and a restarted gateway
  /// — a new connection — is asked again.
  final _reasoningSent = <(String, int), bool>{};

  final GatewayConnect _connect;
  final MessagingConnectionTracer? _telemetry;

  /// Where the `gateway.*` log events go. They carry fixed names and coarse
  /// values, never the text of a message.
  final AppEventLogger _events;

  /// Counts the connections this transport opened, so what was settled on one
  /// is not taken as the next one's state.
  var _connections = 0;

  /// The frame types this connection showed nothing for, as far as they were
  /// reported.
  var _unmapped = UnmappedEvents();
  GatewayRpcClient? _open;
  Future<GatewayRpcClient>? _opening;
  final _awaiting = <String, _OpenRequest>{};

  /// The sessions still listened to after their reply ended, by thread.
  final _idle = <_ThreadOwner, _Watch>{};

  /// The threads whose reply a send settled on a stand-in idle report while
  /// the prompt's own turn was still to come. That turn's end, when it is
  /// seen on the follow-ups, is the same reply and is not logged again.
  final _settledEarly = <_ThreadOwner>{};

  /// The runtime sessions a reply is in flight for, with how many.
  final _replying = <String, int>{};

  final _requestHandlers = <String, ServerRequestHandler>{};
  final _requestValidators = <String, ServerRequestStillApplies>{};
  final _requestStamps = <String, ServerRequestStamp>{};

  /// Bridge answers by request id, in arrival order. A replay on a new socket
  /// resends the answer without running the handler again, once its method's
  /// validator agrees (window metadata always needs one).
  final _bridgeAnswers =
      <
        String,
        ({
          String sessionId,
          Object? stamp,
          Map<String, Object?>? result,
          GatewayRpcException? error,
        })
      >{};

  /// The bridge handler running now, by id, and the socket a replay arrived
  /// on while it ran. The handler runs once; its answer goes to both.
  final _bridgePending = <String, GatewayRpcClient>{};
  final _bridgeWaiters = <String, GatewayRpcClient>{};

  /// A socket between attaching to a session and binding its runtime, and the
  /// bridges that arrived meanwhile. They are dispatched once the resume
  /// answer names the runtime, so the handler sees the session it holds.
  final _awaitingResume = <GatewayRpcClient>{};
  final _heldBridges = <GatewayRpcClient, List<GatewayServerRequest>>{};

  /// The runtime session a thread's turn runs in, when this connection holds
  /// one: a reply in flight, or an owned session. Null otherwise.
  String? runtimeSessionOf(String threadId, {String? profile}) {
    final owner = (profile, threadId);
    return _runtimeOf[owner] ?? _ownedBindings[owner]?.runtimeId;
  }

  /// Holds bridges of [client] until the session it is resuming is bound.
  void _holdBridges(GatewayRpcClient client) => _awaitingResume.add(client);

  /// Dispatches the bridges held while [client] attached, in arrival order.
  void _releaseBridges(GatewayRpcClient client) {
    _awaitingResume.remove(client);
    final held = _heldBridges.remove(client);
    if (held == null) return;
    for (final request in held) {
      _dispatchBridge(client, request);
    }
  }

  /// Dispatches one window-owned bridge to its handler, once per id. A
  /// pending bridge replayed by a resume or an event snapshot takes this path
  /// too, so a reconnect does not lose it.
  void _dispatchBridge(GatewayRpcClient client, GatewayServerRequest request) {
    if (_awaitingResume.contains(client)) {
      (_heldBridges[client] ??= <GatewayServerRequest>[]).add(request);
      return;
    }
    final id = request.id;
    final cached = _bridgeAnswers[id];
    if (cached != null) {
      if (!_mayReleaseBridge(request, cached)) {
        _bridgeAnswers.remove(id);
        client.respondError(
          id,
          kDesktopBridgeNotShownCode,
          kDesktopBridgeNotShownMessage,
        );
        return;
      }
      _sendBridgeAnswer(client, id, cached);
      return;
    }
    if (_bridgePending.containsKey(id)) {
      if (!identical(_bridgePending[id], client)) _bridgeWaiters[id] = client;
      return;
    }
    _bridgePending[id] = client;
    final stamp = _requestStamps[request.method]?.call();
    final handler = _requestHandlers[request.method];
    if (handler == null) {
      const declined = GatewayRpcException(
        kDesktopBridgeNotShownCode,
        kDesktopBridgeNotShownMessage,
      );
      _bridgeAnswers[id] = (
        sessionId: request.sessionId,
        stamp: null,
        result: null,
        error: declined,
      );
      _bridgePending.remove(id);
      _trimBridgeAnswers();
      client.respondError(id, declined.code, declined.message);
      return;
    }
    unawaited(() async {
      Map<String, Object?>? result;
      GatewayRpcException? failure;
      try {
        result = await handler(request, client);
      } on GatewayRpcException catch (exception) {
        failure = exception;
      } on Object catch (exception, stack) {
        reportChatBug(exception, stack, 'a server request handler');
        failure = const GatewayRpcException(-32603, 'Internal error');
      } finally {
        _bridgeAnswers[id] = (
          sessionId: request.sessionId,
          stamp: stamp,
          result: result,
          error: failure,
        );
        _trimBridgeAnswers();
        if (identical(_bridgePending[id], client)) _bridgePending.remove(id);
        final waiter = _bridgeWaiters.remove(id);
        try {
          if (result != null) {
            client.respond(id, result);
            waiter?.respond(id, result);
          } else if (failure != null) {
            client.respondError(id, failure.code, failure.message);
            waiter?.respondError(id, failure.code, failure.message);
          }
        } on Object {
          // The socket went away; the cached answer is resent on a replay.
        }
      }
    }());
  }

  /// Window metadata is never released from the cache without a current
  /// validator: the chat may have gone off screen or the app may have locked.
  /// The other bridges are resent as they were; a validator that answers
  /// false stops them too.
  bool _mayReleaseBridge(
    GatewayServerRequest request,
    ({
      String sessionId,
      Object? stamp,
      Map<String, Object?>? result,
      GatewayRpcException? error,
    })
    cached,
  ) {
    final validate = _requestValidators[request.method];
    if (validate == null) return request.method != 'window.read';
    return validate(request, cached.stamp);
  }

  void _sendBridgeAnswer(
    GatewayRpcClient client,
    String id,
    ({
      String sessionId,
      Object? stamp,
      Map<String, Object?>? result,
      GatewayRpcException? error,
    })
    cached,
  ) {
    try {
      if (cached.result case final result?) {
        client.respond(id, result);
      } else if (cached.error case final error?) {
        client.respondError(id, error.code, error.message);
      }
    } on StateError {
      // The socket went away; the cached answer is resent on a replay.
    }
  }

  void _trimBridgeAnswers() {
    while (_bridgeAnswers.length > 256) {
      _bridgeAnswers.remove(_bridgeAnswers.keys.first);
    }
  }

  /// Has [handler] answer the server requests of [method], which must be one
  /// of [registrableServerRequests]. A later registration for the same method
  /// replaces this one. The returned function removes this registration only.
  void Function() registerServerRequestHandler(
    String method,
    ServerRequestHandler handler, {
    ServerRequestStillApplies? stillApplies,
    ServerRequestStamp? stamp,
  }) {
    if (!registrableServerRequests.contains(method)) {
      throw ArgumentError.value(method, 'method', 'cannot be registered');
    }
    _requestHandlers[method] = handler;
    if (stillApplies == null) {
      _requestValidators.remove(method);
    } else {
      _requestValidators[method] = stillApplies;
    }
    if (stamp == null) {
      _requestStamps.remove(method);
    } else {
      _requestStamps[method] = stamp;
    }
    return () {
      if (identical(_requestHandlers[method], handler)) {
        _requestHandlers.remove(method);
        _requestValidators.remove(method);
        _requestStamps.remove(method);
      }
    };
  }

  /// The runtime session a reply is in flight in, by the thread it belongs to.
  final _runtimeOf = <_ThreadOwner, String>{};

  /// The runtime session of a reply whose connection could not be won back
  /// before the reconnect gave up, by thread. The server may still be running
  /// that turn: opening the thread resumes it with the replay ledger of that
  /// runtime (so the gap is filled by seq, not rebuilt from nothing), and a
  /// stop finds it. Dropped once a resume reaches the server, when a new send
  /// takes the thread over, and with the connection.
  final _lostReplies = <_ThreadOwner, String>{};

  /// The model each thread was last set to from here, by thread.
  final _modelOf = <_ThreadOwner, ModelChoice>{};

  final _ownedBindings = <_ThreadOwner, OwnedSessionBinding>{};

  /// The resumes agent actions wait on, so two at once attach a session once.
  final _agentResumes = <_ThreadOwner, Future<(GatewayRpcClient, String)>>{};
  final _ownedSessions = StreamController<OwnedSessionChange>.broadcast(
    sync: true,
  );
  @override
  Stream<OwnedSessionChange> get ownedSessions => _ownedSessions.stream;

  final _connectionEvents = StreamController<GatewayConnectionEvent>.broadcast(
    sync: true,
  );
  final _billingPending = <OwnedSessionBinding>{};
  final _billingUnavailable = <Object>{};

  /// What the server answered to a branch on this connection: false when it
  /// knew neither branch method, true once one worked. Forgotten with the
  /// connection, as a server may be updated between two.
  bool? _branchSupported;
  @override
  bool? get branchSupported => _branchSupported;
  @override
  bool billingVerificationSupported(OwnedSessionBinding binding) =>
      _ownsBinding(binding) &&
      !_billingUnavailable.contains(binding.connection);
  @override
  Future<Map<String, Object?>> stepUpBilling(
    OwnedSessionBinding binding, {
    required bool Function() authorize,
  }) => _stepUpBilling(binding, authorize: authorize);

  @override
  Stream<GatewayConnectionEvent> get connectionEvents =>
      _connectionEvents.stream;
  @override
  Object? get gatewayConnection => _closed ? null : _connected();
  @override
  bool ownsGatewayConnection(Object connection) =>
      !_closed && identical(_connected(), connection);

  @override
  Future<Map<String, Object?>> respondToConnectorOperation(
    OwnedSessionBinding binding,
    Map<String, Object?> params, {
    required bool Function() authorize,
  }) => _respondToConnectorOperation(binding, params, authorize: authorize);

  @override
  OwnedSessionBinding? ownedSessionFor(String threadId, {String? profile}) {
    final binding = _ownedBindings[(profile, threadId)];
    return binding != null && _ownsBinding(binding) ? binding : null;
  }

  @override
  Future<Map<String, Object?>> readOwnedSession(
    OwnedSessionBinding binding,
    String method,
  ) => _readOwnedSession(binding, method);

  @override
  Future<Map<String, Object?>?> readAttached(
    String threadId, {
    String? profile,
    required String method,
    Map<String, Object?> params = const {},
    required Duration timeout,
  }) => _readAttached(
    threadId,
    profile: profile,
    method: method,
    params: params,
    timeout: timeout,
  );

  @override
  Future<Map<String, Object?>> act(
    String threadId, {
    String? profile,
    required String method,
    Map<String, Object?> params = const {},
    required Duration timeout,
  }) => _actOnAgent(
    threadId,
    profile: profile,
    method: method,
    params: params,
    timeout: timeout,
  );

  /// Shared authenticated RPC for profile and Bot Mode repositories.
  @override
  Future<Map<String, Object?>> request(
    String method, [
    Map<String, Object?> params = const {},
  ]) async => _call(await _client(), method, params);

  /// Like [request], but a call that gets no answer within [timeout] throws
  /// [GatewayRequestTimeout] and leaves the connection, and the replies
  /// running on it, alone.
  @override
  Future<Map<String, Object?>> requestKeepingConnection(
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  }) async => (await requestKeepingConnectionOnClient(
    method,
    params,
    timeout: timeout,
  )).$1;

  /// [requestKeepingConnection], also saying which connection carried the
  /// call (the token `GatewayConnectionTransport.gatewayConnection` gives),
  /// for a call whose server request comes back on that connection alone.
  @override
  Future<(Map<String, Object?>, Object)> requestKeepingConnectionOnClient(
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  }) async {
    final client = await _client();
    return (
      await client.requestWithin(method, params, timeout: timeout),
      client,
    );
  }

  @override
  Future<Map<String, Object?>> requestOn(
    Object connection,
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  }) async {
    final open = _connected();
    if (_closed || open == null || !identical(open, connection)) {
      throw const GatewayConnectionClosed();
    }
    // A socket the OS dropped while nothing watched it would fail this call
    // only after its timeout; check one that went quiet first, as `_client`
    // does, and drop a dead one.
    if (open.isStale && !await _alive(open)) {
      _drop(open);
      throw const GatewayConnectionClosed();
    }
    return open.requestWithin(method, params, timeout: timeout);
  }

  @override
  Future<List<SlashCommand>> slashCommands({
    String? threadId,
    String? profile,
  }) => _slashCommands(threadId: threadId, profile: profile);

  @override
  Future<SlashCommandResult> runSlashCommand({
    String? threadId,
    String? profile,
    required String command,
  }) =>
      _runSlashCommand(threadId: threadId, profile: profile, command: command);

  @override
  Stream<ChatEvent> send({
    String? threadId,
    String? profile,
    required String text,
    List<OutgoingAttachment> attachments = const [],
    ModelChoice? model,
    bool queued = false,
    WorkspaceChoice? workspace,
    void Function()? onSubmitting,
    bool voiceTurn = false,
    bool interrupted = false,
    bool Function()? authorize,
  }) => _send(
    threadId: threadId,
    profile: profile,
    text: text,
    attachments: attachments,
    model: model,
    queued: queued,
    workspace: workspace,
    onSubmitting: onSubmitting,
    voiceTurn: voiceTurn,
    interrupted: interrupted && voiceTurn,
    authorize: authorize,
  );

  @override
  Stream<ChatEvent> sendQueued({
    String? threadId,
    String? profile,
    required String text,
    List<OutgoingAttachment> attachments = const [],
    ModelChoice? model,
    required Future<void> Function() beforeSubmit,
    Future<void> Function()? onNotSubmitted,
    bool Function()? queueDispatchAllowed,
  }) {
    if (profile == null || profile.trim().isEmpty) {
      return Stream.error(
        QueueSubmissionNotStarted(StateError('Queued profile unresolved')),
      );
    }
    return _send(
      threadId: threadId,
      profile: profile,
      text: text,
      attachments: attachments,
      model: model,
      queued: true,
      beforeSubmit: beforeSubmit,
      onNotSubmitted: onNotSubmitted,
      queueDispatchAllowed: queueDispatchAllowed,
    );
  }

  /// The connections being probed, so callers that arrive meanwhile wait for
  /// the same answer instead of each waiting out a probe of their own.
  final _probes = <GatewayRpcClient, Future<bool>>{};

  /// Completes (and is replaced) each time [checkConnection] runs.
  var _nudge = Completer<void>();

  @override
  Future<void> checkConnection() async {
    // A reconnect waiting for the network tries again now, with a new window.
    final woken = _nudge;
    _nudge = Completer<void>();
    woken.complete();
    final open = _connected();
    if (open == null || await _alive(open)) return;
    _drop(open);
  }

  @override
  Stream<ChatEvent> followUps(String threadId, {String? profile}) =>
      _followUps(threadId, profile: profile);

  @override
  Future<Map<String, String>> activeStatuses({String? profile}) async =>
      await activeStatusesAnswered(profile: profile) ?? const {};

  @override
  Future<Map<String, String>?> activeStatusesAnswered({String? profile}) async {
    final GatewayRpcClient client;
    final Map<String, Object?> result;
    try {
      client = await _client();
      result = await _call(client, 'session.active_list', {
        'profile': ?profile,
      });
    } on Exception {
      // Offline or an older server: no answer. A bug is not hidden.
      return null;
    }
    // An answer without its list, or with a row it cannot read, says nothing
    // of the sessions it fails to name: a missing session would read as not
    // running. An empty list is a real answer, and so is a row that names no
    // stored session at all (a live id only), which belongs to no chat here.
    if (result['sessions'] case final List<Object?> rows) {
      for (final row in rows) {
        if (row is! Map<String, Object?>) return null;
        final key = row['session_key'];
        if (key == null || key == '') continue;
        if (key is! String || row['status'] is! String) return null;
      }
    } else {
      return null;
    }
    return _statusesOf(result);
  }

  @override
  Future<bool> answerApproval(String requestId, String choice) =>
      _answerApproval(requestId, choice);

  @override
  Future<bool> answerClarify(
    String requestId,
    List<String> values, {
    String? questionId,
    bool multiSelect = false,
  }) => _answerClarify(
    requestId,
    values,
    questionId: questionId,
    multiSelect: multiSelect,
  );

  @override
  Future<List<ApprovalRequest>> pendingApprovals({
    required String threadId,
    String? profile,
  }) => _pendingApprovals(threadId: threadId, profile: profile);

  /// `request.answer` resolves an open server-to-client request by its id,
  /// with no session attached, for a client that never received the frame.
  /// A request the server raised as an event (`approval.request`,
  /// `clarify.request`), or any request on a server without
  /// `request.answer`, takes the older answers: `approval.respond`,
  /// `clarify.respond`. An approval `request.answer` does not know (`expired`)
  /// may still be one of those, so it is tried there too; a question's
  /// `expired` is final.
  ///
  /// The chat is never resumed to answer: that rebuilds the session, may
  /// start Hermes' continuation of an interrupted turn and can take the live
  /// session from the socket that owns it. `approval.respond` names the chat
  /// by its stored id, which Hermes accepts as the durable identity of a live
  /// session.
  @override
  Future<bool> answerOpenRequest(
    String requestId,
    OpenRequestAnswer answer, {
    String? threadId,
    String? profile,
    bool raisedAsEvent = false,
    DateTime? deadline,
  }) => _answerOpenRequest(
    requestId,
    answer,
    threadId: threadId,
    profile: profile,
    raisedAsEvent: raisedAsEvent,
    deadline: deadline,
  );

  @override
  Future<bool> answerVault(
    String requestId,
    VaultKind kind, {
    String identifier = '',
    String password = '',
    String code = '',
  }) => _answerVault(
    requestId,
    kind,
    identifier: identifier,
    password: password,
    code: code,
  );

  @override
  Future<bool> stopReply(String threadId, {String? profile}) =>
      _stopReply(threadId, profile: profile);

  @override
  Future<int?> undoLastTurn(
    String threadId, {
    String? profile,
    bool retry = false,
  }) => _undoLastTurn(threadId, profile: profile, retry: retry);

  @override
  Future<BranchedThread?> branchThread(
    String threadId, {
    String? profile,
    int dropTurns = 0,
    String? idempotencyKey,
  }) => _branchThread(
    threadId,
    profile: profile,
    dropTurns: dropTurns,
    idempotencyKey: idempotencyKey,
  );

  @override
  Future<CheckpointList> listCheckpoints(OwnedSessionBinding binding) =>
      _listCheckpoints(binding);

  @override
  Future<CheckpointList> listCheckpointsResuming(
    String threadId, {
    String? profile,
  }) => _listCheckpointsResuming(threadId, profile);

  @override
  Future<CheckpointChanges> checkpointChanges(
    OwnedSessionBinding binding,
    String hash,
  ) => _checkpointChanges(binding, hash);

  @override
  Future<CheckpointRestore> restoreCheckpoint(
    String threadId, {
    String? profile,
    required String hash,
    String? filePath,
  }) => _restoreCheckpoint(threadId, profile, hash, filePath);

  @override
  Future<ContextBreakdown> contextBreakdown(OwnedSessionBinding binding) =>
      _contextBreakdown(binding);

  @override
  Future<CompressionResult> compressSession(
    String threadId, {
    String? profile,
    String? focus,
  }) => _compressSession(threadId, profile, focus);

  @override
  Future<bool> skipUnsupported(String requestId, UnsupportedKind kind) =>
      _skipUnsupported(requestId, kind);

  @override
  Future<void> close() async {
    _closed = true;
    final open = _open;
    _open = null;
    final idle = _idle.values.toList();
    _idle.clear();
    _settledEarly.clear();
    _lostReplies.clear();
    _ownedBindings.clear();
    unawaited(_ownedSessions.close());
    unawaited(_connectionEvents.close());
    for (final watch in idle) {
      await watch.close();
    }
    // Not awaited: the socket may already be gone, and closing a channel whose
    // peer has left can wait forever. Nothing here needs the close to finish.
    unawaited(open?.close());
  }

  /// Set by [close]. A reply still running then would otherwise reconnect on
  /// the socket that close just ended, and leave the new one open.
  var _closed = false;
}
