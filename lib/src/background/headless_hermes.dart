/// Runs Hermes work with no screen, for background refresh, App Intents and
/// notification actions.
///
/// It reads the same saved server and stored session the app does, but never
/// signs anybody out: whatever goes wrong, the stored session stays as it was
/// and the app in front decides what to do about it.
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_otel/flutter_otel.dart' show AppEventLogger;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_channel/stream_channel.dart';

import '../api/hermes_api_client.dart';
import '../api/hermes_repositories.dart';
import '../api/request_timeout.dart';
import '../auth/account_key.dart';
import '../auth/auth_controller.dart';
import '../auth/native_login_flow.dart';
import '../auth/page_token.dart';
import '../auth/server_address.dart';
import '../auth/token_store.dart';
import '../app_lock/app_lock_controller.dart';
import '../chat/gateway/gateway_connection.dart';
import '../chat/gateway/hermes_gateway_transport.dart';
import '../chat/reasoning_settings.dart';
import '../models/hermes_session.dart';
import '../models/hermes_status.dart';
import '../surfaces/surface_snapshot.dart';
import '../surfaces/surface_snapshot_builder.dart';
import '../surfaces/surface_snapshot_store.dart';
import '../telemetry/telemetry.dart';
import 'entry_points.dart';

/// How a headless run ended. Callers switch over it, so a new case breaks
/// their build rather than going unhandled.
sealed class HeadlessOutcome<T> {
  const HeadlessOutcome();
}

/// The work ran and produced [value].
final class HeadlessDone<T> extends HeadlessOutcome<T> {
  const HeadlessDone(this.value);

  final T value;
}

/// Why a run found nobody signed in.
enum SignedOutReason {
  /// No server address is saved.
  noServer,

  /// The server needs a sign-in and no session is stored.
  noSession,

  /// The stored session was issued by another server than the one the saved
  /// address leads to now (a redirect to another host, say). It stays stored.
  otherServer,

  /// The server rejected the refresh token. The stored session is untouched:
  /// the app in front may have rotated it meanwhile, so this is a lost
  /// race as often as it is a sign-out.
  rejected,
}

/// Nobody is signed in: no server saved, no session stored, a session another
/// server issued, or the server rejected the refresh token. Stored state is
/// untouched, even in the last two cases.
final class HeadlessSignedOut<T> extends HeadlessOutcome<T> {
  const HeadlessSignedOut([this.reason = SignedOutReason.rejected]);

  final SignedOutReason reason;

  /// Whether storage itself holds no server or session, which no other
  /// isolate's write can contradict.
  bool get nothingStored =>
      reason == SignedOutReason.noServer || reason == SignedOutReason.noSession;
}

/// Secure storage cannot be read yet (on iOS: before the first unlock after
/// the device started).
final class HeadlessLocked<T> extends HeadlessOutcome<T> {
  const HeadlessLocked();
}

/// Hermes did not answer in time: the server was unreachable, the refresh
/// failed for another reason, the time budget ran out or the work threw.
final class HeadlessUnreachable<T> extends HeadlessOutcome<T> {
  const HeadlessUnreachable();
}

/// What a headless run is wired to. A run uses the device's own parts unless
/// told otherwise, which only tests do.
class HeadlessDeps {
  const HeadlessDeps({
    this.tokenStore,
    this.prefs,
    this.devServerUrl,
    this.telemetry,
    this.adapter,
    this.openSocket,
    this.minRefreshBudget = const Duration(seconds: 4),
    this.rejectionRecheck = const Duration(seconds: 1),
    this.closeGrace = const Duration(seconds: 3),
    this.snapshotStore,
    this.appLockOn,
  });

  final TokenStore? tokenStore;
  final SharedPreferencesAsync? prefs;

  /// The server given at build time; empty for none.
  final String? devServerUrl;
  final ConnectionTelemetryFactory? telemetry;
  final HttpClientAdapter? adapter;
  final Future<StreamChannel<String>> Function(Uri uri)? openSocket;

  /// The least time a run must have left for a refresh to start: a refresh
  /// that the budget would cut off may rotate the refresh token without the
  /// new pair ever being stored.
  final Duration minRefreshBudget;

  /// How long a rejected refresh waits for another isolate's write to land in
  /// storage before the run gives up on the session.
  final Duration rejectionRecheck;

  /// How long a run that is winding down waits, in all: for a body to settle
  /// after the session failed, for a refresh in flight to store its pair, and
  /// for the sockets to close. One window, counted from the first of them.
  final Duration closeGrace;

  /// Where [HeadlessHermes.refreshSnapshot] writes; the App Group by default.
  final SurfaceSnapshotStore? snapshotStore;

  /// Whether App Lock is on, which keeps titles out of the snapshot; asked
  /// when the snapshot is saved. The saved setting by default, where
  /// unreadable counts as on.
  final Future<bool> Function()? appLockOn;
}

/// Runs [body] against the saved server with the stored session, within
/// [timeout] for connecting and work together. [task] names the run in
/// telemetry, and [attributes] (counts and flags, never ids or text) are on
/// its span from the start, so a run that never reaches [body] carries them
/// too. Nothing is thrown: a failing [body] ends as
/// [HeadlessUnreachable], since a background callback that throws is reported
/// to the system as a failure.
///
/// A refresh that is under way when the run ends is waited for (within
/// [HeadlessDeps.closeGrace], which all the waiting of a run shares) so the
/// pair it rotated is stored before the caller lets the operating system
/// suspend the app. After the run ends, nothing the body still does reaches
/// the server.
Future<HeadlessOutcome<T>> withHeadlessHermes<T>(
  Future<T> Function(HeadlessHermes hermes) body, {
  required String task,
  Map<String, Object> attributes = const {},
  Duration timeout = const Duration(seconds: 25),
  HeadlessDeps? deps,
}) async {
  final wiring = deps ?? const HeadlessDeps();
  final run = _Run(
    wiring,
    wiring.telemetry ?? backgroundTelemetry,
    DateTime.now().add(timeout),
  );
  final span = _quiet(
    () => run
        .telemetry(const {})
        .tracer
        ?.startSpan(
          'background.task',
          attributes: {...attributes, 'task': task},
        ),
  );
  var ended = _Ended<T>('failed', const HeadlessUnreachable());
  try {
    ended = await run
        .execute(body)
        .timeout(
          timeout,
          onTimeout: () => _Ended('timeout', const HeadlessUnreachable()),
        );
  } on Object catch (error) {
    ended = _Ended.failed(error);
  } finally {
    await run.close();
    if (span != null) {
      _quiet(() {
        span
          ..setAttributes(run.serverAttributes)
          ..setAttributes(run.annotations)
          ..setAttribute('outcome', ended.outcome)
          ..setAttribute('error.type', ended.errorType)
          ..end();
      });
    }
  }
  return ended.result;
}

/// The Hermes connection a headless run works with.
class HeadlessHermes {
  HeadlessHermes._(this._connection, this._run);

  final _Connection _connection;
  final _Run _run;

  /// The repositories the app's screens use.
  HermesRepositories get repositories => _connection.repositories;

  Future<List<String?>>? _profileNames;

  /// The server's profile names, read once per run; `[null]`, the server's
  /// default profile, when they cannot be read, which is not kept: the next
  /// call asks again. Throws once the session has failed, so that the run
  /// ends as signed out rather than with a default profile.
  Future<List<String?>> profiles() => _profileNames ??= _readProfiles();

  Future<List<String?>> _readProfiles() async {
    try {
      final names = [
        for (final profile in await repositories.profiles.list()) profile.name,
      ];
      if (names.isEmpty) return _unread();
      return names;
    } on Object {
      if (_connection.auth?.stopped.isCompleted ?? false) rethrow;
      return _unread();
    }
  }

  List<String?> _unread() {
    _profileNames = null;
    return const [null];
  }

  /// A gateway transport on a socket of its own, closed when the run ends.
  HermesGatewayTransport transport() => _run._openTransport(_connection);

  /// What is left until the run is cut off, counted from before it connected.
  Duration get untilDeadline => _run._deadline.difference(DateTime.now());

  /// Adds [value] to the run's `background.task` span as [name]. Counts and
  /// flags only: the span never holds ids, titles or text.
  void annotate(String name, Object value) => _run.annotations[name] = value;

  /// Tells this account on this server from any other (`accountKeyFor`).
  String get accountKey => _connection.accountKey;

  /// The store [refreshSnapshot] writes to, for what reacts to its writes.
  SurfaceSnapshotStore get snapshotStore =>
      _run.snapshotStore(_connection.repositories);

  /// Reads every profile's chats, Kanban and schedules, builds the snapshot
  /// and stores it for the widgets. With [pending] those are the open
  /// requests of every profile and replace the stored ones; without it the
  /// stored requests stay. The snapshot is saved only if nobody wrote since
  /// this read the stored one, nobody signed out and the run is not over;
  /// otherwise it is dropped whole and this is null.
  Future<SurfaceSnapshot?> refreshSnapshot({List<PendingRequest>? pending}) =>
      _run.refreshSnapshot(_connection.repositories, pending);
}

class _Ended<T> {
  const _Ended(this.outcome, this.result, {this.errorType});

  _Ended.failed(Object error)
    : outcome = 'failed',
      result = const HeadlessUnreachable(),
      errorType = error.runtimeType.toString();

  /// The `outcome` the run's span records.
  final String outcome;
  final HeadlessOutcome<T> result;
  final String? errorType;
}

class _Run {
  _Run(this._deps, ConnectionTelemetryFactory telemetry, this._deadline)
    : telemetry = ((attributes) =>
          _quiet(() => telemetry(attributes)) ?? const ConnectionTelemetry());

  final HeadlessDeps _deps;

  /// The factory for this run's connections; a throwing one yields none.
  final ConnectionTelemetryFactory telemetry;
  final DateTime _deadline;
  final _transports = <HermesGatewayTransport>[];
  final _clients = <Dio>[];
  final _reasoning = ReasoningSettings();
  _HeadlessAuth? _auth;
  var _closed = false;

  Map<String, Object> serverAttributes = const {};

  /// What the body added to the run's span.
  final annotations = <String, Object>{};

  DateTime? _graceEnds;

  /// What is left of the one window a winding-down run may wait in.
  Duration _graceLeft() {
    final ends = _graceEnds ??= DateTime.now().add(_deps.closeGrace);
    final left = ends.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// A client for [baseUrl] that [close] shuts down.
  Dio client(
    String baseUrl,
    ConnectionTelemetry connection, {
    Duration receive = const Duration(seconds: 12),
  }) {
    if (_closed) throw StateError('The headless run has ended');
    final client = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: receive,
      ),
    );
    if (_deps.adapter case final adapter?) client.httpClientAdapter = adapter;
    client.interceptors.addAll([
      RequestTimeoutInterceptor(),
      ?connection.interceptor,
    ]);
    _clients.add(client);
    return client;
  }

  Future<_Ended<T>> execute<T>(Future<T> Function(HeadlessHermes) body) async {
    final opened = await _Connection.open(this, _deps, _deadline);
    serverAttributes = opened.serverAttributes;
    final connection = opened.connection;
    if (connection == null) return _refused<T>(opened.refusal!);
    _auth = connection.auth;
    final hermes = HeadlessHermes._(connection, this);
    final bodyEnd = () async {
      try {
        return _Ended<T>('ok', HeadlessDone(await body(hermes)));
      } on Object catch (error) {
        return _Ended<T>.failed(error);
      }
    }();
    final stop = connection.auth?.stopped.future;
    if (stop == null) return bodyEnd;
    final first = await Future.any<_Ended<T>?>([
      bodyEnd,
      stop.then((_) => null),
    ]);
    if (first != null) return first;
    // The session failed under the body. It is why a body that then fails
    // did so, but one that got through anyway keeps its result.
    final authEnded = _Ended<T>('auth_failed', switch (await stop) {
      _Stop.signedOut => const HeadlessSignedOut(),
      _Stop.unreachable => const HeadlessUnreachable(),
    });
    final settled = await bodyEnd.timeout(
      _graceLeft(),
      onTimeout: () => authEnded,
    );
    return settled.outcome == 'ok' ? settled : authEnded;
  }

  _Ended<T> _refused<T>(String outcome) => _Ended(outcome, switch (outcome) {
    'no_server' => const HeadlessSignedOut(SignedOutReason.noServer),
    'no_session' => const HeadlessSignedOut(SignedOutReason.noSession),
    'other_server' => const HeadlessSignedOut(SignedOutReason.otherServer),
    'locked' => const HeadlessLocked(),
    _ => const HeadlessUnreachable(),
  });

  HermesGatewayTransport _openTransport(_Connection connection) {
    if (_closed) throw StateError('The headless run has ended');
    final connectionTelemetry = connection.repositories.telemetry;
    final tracer = _quiet(connectionTelemetry.gateway);
    final transport = HermesGatewayTransport(
      connect: hermesGatewayConnect(
        baseUrl: connection.baseUrl,
        authRequired: connection.authRequired,
        api: connection.repositories.api,
        telemetry: tracer,
        open: _deps.openSocket ?? openWebSocket,
      ),
      telemetry: tracer,
      events: _quietEvents(connectionTelemetry.events),
      showReasoning: _reasoning.streamChoice,
    );
    _transports.add(transport);
    return transport;
  }

  SurfaceSnapshotStore? _store;

  SurfaceSnapshotStore snapshotStore(HermesRepositories repositories) =>
      _store ??=
          _deps.snapshotStore ??
          SurfaceSnapshotStore(events: repositories.telemetry.events);

  Future<SurfaceSnapshot?> refreshSnapshot(
    HermesRepositories repositories,
    List<PendingRequest>? pending,
  ) async {
    final store = snapshotStore(repositories);
    final previous = await store.read();
    final built = await SurfaceSnapshotBuilder(repositories).build(
      signedIn: true,
      previous: previous,
      refreshRemote: true,
      pending: pending,
    );
    annotations
      ..['snapshot.sources_failed'] = built.sourcesFailed
      // A later build in the same run must not keep an earlier one's list.
      ..remove('snapshot.sources_errored')
      ..remove('snapshot.sources_error_types')
      ..remove('snapshot.sources_timed_out');
    for (final MapEntry(:key, :value) in built.failures.attributes.entries) {
      annotations['snapshot.$key'] = value;
    }
    return store.writeIfCurrent(
      built.snapshot,
      appLockOn: _deps.appLockOn ?? AppLockController.savedEnabled,
      cancelled: () => _closed,
    );
  }

  /// Ends the run: no new refresh or request starts, the sockets are closed
  /// at once, a refresh in flight gets to store its pair, then every client
  /// is closed so that nothing the body still does reaches the server.
  Future<void> close() async {
    _closed = true;
    // Started before the wait for the refresh, so a run whose grace the
    // refresh uses up has still closed them.
    final closing = Future.wait([
      for (final transport in _transports)
        transport.close().catchError((Object _) {}),
    ]);
    await _auth?.shutdown(_graceLeft());
    await closing.timeout(_graceLeft(), onTimeout: () => const []);
    for (final client in _clients) {
      client.close(force: true);
    }
  }
}

class _Opened {
  const _Opened.refused(String this.refusal, [this.serverAttributes = const {}])
    : connection = null;
  const _Opened.connected(_Connection this.connection, this.serverAttributes)
    : refusal = null;

  final _Connection? connection;
  final String? refusal;
  final Map<String, Object> serverAttributes;
}

class _Connection {
  _Connection({
    required this.baseUrl,
    required this.authRequired,
    required this.accountKey,
    required this.repositories,
    this.auth,
  });

  /// The server's answer to `/api/status`, the saved session, and everything
  /// built from them; or why there is none.
  static Future<_Opened> open(
    _Run run,
    HeadlessDeps deps,
    DateTime deadline,
  ) async {
    final configured = deps.devServerUrl ?? kDevServerUrlDefine;
    final raw = configured.isNotEmpty
        ? configured
        : await (deps.prefs ?? SharedPreferencesAsync()).getString(
            kSavedServerUrlKey,
          );
    final typed = raw == null ? null : normalizeServerUrl(raw);
    if (typed == null) return const _Opened.refused('no_server');

    final unconnected = run.telemetry(const {});
    final store = deps.tokenStore ?? TokenStore(events: unconnected.events);
    // Read before any request: a locked keychain ends the run on its own.
    final stored = await store.readState(repair: false);
    if (stored is SessionUnreadable) {
      return _Opened.refused(stored.locked ? 'locked' : 'unreachable');
    }

    final HermesStatus status;
    var normalized = typed;
    try {
      final probe = await HermesApiClient(
        run.client(typed, unconnected, receive: const Duration(seconds: 8)),
      ).probeStatus();
      status = probe.status;
      final redirected = probe.redirectedTo;
      if (redirected != null &&
          redirectsToUnacceptedCleartext(typed, redirected)) {
        // The stored tokens must not follow a redirect to cleartext across
        // the internet, as AuthController.connect refuses it too.
        return const _Opened.refused('unreachable');
      }
      normalized = redirected ?? typed;
    } on Object {
      return const _Opened.refused('unreachable');
    }
    final attributes = status.serverAttributes;
    final telemetry = run.telemetry(attributes);

    HermesSession? held;
    if (status.authRequired) {
      final session = stored.session;
      // A session another dashboard minted is no use here. One stored before
      // the minter was recorded is taken as the saved address's.
      if (session == null) return _Opened.refused('no_session', attributes);
      if (!sessionServes(
        session.serverUrl ?? typed,
        typed: typed,
        redirectedTo: normalized,
      )) {
        return _Opened.refused('other_server', attributes);
      }
      held = session.boundTo(normalized);
    }

    final authed = run.client(normalized, telemetry);
    _HeadlessAuth? auth;
    if (held != null) {
      auth = _HeadlessAuth(
        baseUrl: normalized,
        session: held,
        store: store,
        tokenDio: run.client(normalized, telemetry),
        events: _quietEvents(telemetry.events),
        deadline: deadline,
        minRefreshBudget: deps.minRefreshBudget,
        rejectionRecheck: deps.rejectionRecheck,
      );
      authed.interceptors.add(auth.interceptor(authed));
    } else {
      final page = PageToken(
        HermesApiClient(run.client(normalized, telemetry)),
      );
      authed.interceptors.add(pageTokenInterceptor(authed, page));
    }
    return _Opened.connected(
      _Connection(
        baseUrl: normalized,
        authRequired: status.authRequired,
        accountKey: accountKeyFor(normalized, held),
        repositories: HermesRepositories(
          HermesApiClient(authed),
          telemetry: telemetry,
        ),
        auth: auth,
      ),
      attributes,
    );
  }

  final String baseUrl;
  final bool authRequired;
  final String accountKey;
  final HermesRepositories repositories;
  final _HeadlessAuth? auth;
}

/// Why the session ended a run.
enum _Stop { signedOut, unreachable }

/// The longest one attempt at a refresh waits, as in the app.
const _maxRefreshAttempt = Duration(seconds: 12);

/// Attaches the stored session's token and refreshes it at most once per run,
/// writing the new pair back only when storage still holds the pair that was
/// spent. It never clears or overwrites a session otherwise: the foreground
/// app may rotate the same tokens at about the same time, and signing out is
/// its decision alone.
class _HeadlessAuth {
  _HeadlessAuth({
    required this.baseUrl,
    required this.session,
    required this.store,
    required this.tokenDio,
    required this.events,
    required this.deadline,
    required this.minRefreshBudget,
    required this.rejectionRecheck,
  });

  final String baseUrl;
  final TokenStore store;
  final Dio tokenDio;
  final AppEventLogger events;
  final DateTime deadline;
  final Duration minRefreshBudget;
  final Duration rejectionRecheck;

  HermesSession session;

  /// Completes with why the run cannot go on, once the session is of no use.
  final stopped = Completer<_Stop>();

  var _refreshed = false;
  var _proactiveTried = false;
  var _closing = false;
  Future<HermesSession?>? _inFlight;

  /// Whether the run is over, so nothing may start.
  bool get _over => _closing || stopped.isCompleted;

  /// Stops new refreshes and requests, then waits up to [grace] for a refresh
  /// in flight, which must store the pair it rotated.
  Future<void> shutdown(Duration grace) async {
    _closing = true;
    final running = _inFlight;
    if (running == null) return;
    try {
      await running.timeout(grace);
    } on Object {
      // Gave up waiting; the refresh may still finish without being stored.
    }
  }

  Interceptor interceptor(Dio dio) => InterceptorsWrapper(
    onRequest: (options, handler) async {
      DioException? refusal;
      try {
        await _ensureFresh();
        if (_over) {
          refusal = DioException(
            requestOptions: options,
            type: DioExceptionType.cancel,
            error: 'The headless run has ended',
          );
        } else {
          options.headers['Authorization'] = 'Bearer ${session.accessToken}';
        }
      } on Object catch (error) {
        refusal = DioException(requestOptions: options, error: error);
      }
      if (refusal != null) return handler.reject(refusal);
      handler.next(options);
    },
    onError: (error, handler) async {
      final options = error.requestOptions;
      if (error.response?.statusCode != 401 ||
          options.extra['hermes_retried'] == true ||
          _over ||
          session.refreshToken.isEmpty) {
        return handler.next(error);
      }
      HermesSession? current;
      try {
        // A request sent with a token another request has since rotated away
        // only needs the new one.
        final sentStale =
            options.headers['Authorization'] != 'Bearer ${session.accessToken}';
        current = sentStale ? session : await _renew(session);
      } on Object {
        current = null;
      }
      if (current == null) return handler.next(error);
      options
        ..headers['Authorization'] = 'Bearer ${current.accessToken}'
        ..extra['hermes_retried'] = true;
      try {
        handler.resolve(await dio.fetch<dynamic>(options));
      } on DioException catch (e) {
        handler.next(e);
      }
    },
  );

  /// Refreshes ahead of a request when the access token is about to expire,
  /// once per run: a pair that is still expiring after that (a skewed clock)
  /// would otherwise read the keychain for every request.
  Future<void> _ensureFresh() async {
    if (_inFlight case final running?) {
      await running;
      return;
    }
    if (_proactiveTried ||
        !session.needsRefresh() ||
        session.refreshToken.isEmpty) {
      return;
    }
    _proactiveTried = true;
    await _renew(session);
  }

  Future<HermesSession?> _renew(HermesSession rejected) =>
      _inFlight ??= _renewOnce(rejected)
          .then<HermesSession?>((s) => s, onError: (Object _) => null)
          .whenComplete(() => _inFlight = null);

  Future<HermesSession?> _renewOnce(HermesSession held) async {
    final adopted = _newerStored(held, await _stored());
    if (adopted != null) return session = adopted;
    if (_refreshed || _over) return null;
    final remaining = deadline.difference(DateTime.now());
    // Spending the refresh token needs time to store the new one.
    if (remaining < minRefreshBudget) return _stop(_Stop.unreachable);
    _refreshed = true;

    final HermesSession refreshed;
    try {
      final half = remaining ~/ 2;
      refreshed = (await refreshNativeSession(
        baseUrl,
        held,
        httpClient: tokenDio,
        attemptTimeout: half < _maxRefreshAttempt ? half : _maxRefreshAttempt,
      )).rotatedFrom(held);
    } on NativeLoginException catch (e) {
      if (!e.rejected) return _stop(_Stop.unreachable);
      return _rejected(held);
    } on Object {
      return _stop(_Stop.unreachable);
    }

    session = refreshed;
    await _writeBack(held, refreshed);
    return _over ? null : session;
  }

  /// Compare and write under the same cross-engine lock as foreground
  /// sign-in and sign-out. An unreadable store cannot authorize a write.
  Future<void> _writeBack(HermesSession spent, HermesSession refreshed) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        if (await store.replace(spent, refreshed)) return;
        final adopted = _newerStored(spent, await _stored());
        if (adopted != null) {
          session = adopted;
        } else {
          _stop(_Stop.unreachable);
        }
        return;
      } on Object catch (error) {
        if (attempt == 2) {
          events('auth.session.store_failed', {
            'error.type': error.runtimeType.toString(),
          });
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  /// The server refused [held]'s refresh token. The app in front may have
  /// rotated the pair, and its write may still be under way, so storage is
  /// read again a moment later, as `AuthController` does. Storage is never
  /// cleared: the app finds out for itself.
  Future<HermesSession?> _rejected(HermesSession held) async {
    HermesSession? current;
    for (final wait in [Duration.zero, rejectionRecheck]) {
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      current = await _stored();
      final adopted = _newerStored(held, current);
      if (adopted != null) return session = adopted;
    }
    if (current != null && current.refreshToken != held.refreshToken) {
      events('background.refresh_conflict');
      return _stop(_Stop.unreachable);
    }
    return _stop(_Stop.signedOut);
  }

  HermesSession? _newerStored(HermesSession held, HermesSession? stored) =>
      stored != null && stored.sameOwner(held) && stored.isNewerThan(held)
      ? stored
      : null;

  Future<HermesSession?> _stored() async => (await _storedState())?.session;

  Future<SessionRead?> _storedState() async {
    try {
      return await store.readState(repair: false);
    } on Object {
      return null;
    }
  }

  HermesSession? _stop(_Stop reason) {
    if (!stopped.isCompleted) stopped.complete(reason);
    return null;
  }
}

/// Runs [action] and returns its result, or null when it throws: telemetry
/// must never break background work.
R? _quiet<R>(R Function() action) {
  try {
    return action();
  } on Object {
    return null;
  }
}

AppEventLogger _quietEvents(AppEventLogger events) =>
    (name, [attributes = const {}]) => _quiet(() => events(name, attributes));
