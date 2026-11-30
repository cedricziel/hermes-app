import 'package:dio/dio.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show LogRecord, Logger, StatusCode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/api/response_status.dart';
import 'package:hermes_app/src/chat/gateway/ticket_mint_gate.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/models/hermes_session.dart';
import 'package:hermes_app/src/telemetry/telemetry.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fake_hermes_server.dart';
import 'support/memory_token_store.dart';
import 'support/recording_tracer.dart';
import 'support/recorded_events.dart';

// Nothing listens on port 1, so a request that reaches the socket is refused.
const _baseUrl = 'http://127.0.0.1:1';
const _identity = {'user_id': 'u1', 'provider': 'oidc'};
const _storedSession = HermesSession(
  accessToken: 'access-1',
  refreshToken: 'refresh-1',
  expiresAt: 4102444800,
  provider: 'oidc',
  userId: 'u1',
  serverUrl: _baseUrl,
);

class _NoLogs extends Logger {
  @override
  void emit(LogRecord record) {}
}

void main() {
  late FakeHermesServer server;
  late RecordedEvents events;
  late AuthController controller;
  late List<Duration> slept;
  late int unreachable;
  late RecordingTracer tracer;
  late bool refuseAtSocket;
  Future<void> Function()? onRetryWait;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    slept = [];
    unreachable = 0;
    tracer = RecordingTracer();
    refuseAtSocket = false;
    onRetryWait = null;
    server = FakeHermesServer()
      ..on('GET', '/api/status', {'auth_required': true})
      ..on('GET', '/api/auth/providers', {'providers': []})
      ..on('GET', '/api/auth/me', _identity)
      ..on('POST', '/api/auth/ws-ticket', {'detail': 'no'}, status: 401)
      ..on('POST', '/auth/native/refresh', {
        'access_token': 'access-2',
        'refresh_token': 'refresh-2',
        'expires_at': 4102444800,
        ..._identity,
      });
    events = RecordedEvents();
    final transport = server.dio();
    addTearDown(transport.close);
    controller = AuthController(
      tokenStore: MemoryTokenStore(_storedSession),
      devServerUrl: _baseUrl,
      telemetry: (attributes) => ConnectionTelemetry(
        interceptor: httpInterceptor(_NoLogs(), tracer),
        events: events.connection(attributes).events,
      ),
      rejectionRecheck: Duration.zero,
      getRetryDelay: (delay) async {
        slept.add(delay);
        await onRetryWait?.call();
      },
      interceptors: [
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            // The network is down for the first `unreachable` requests.
            if (refuseAtSocket && options.path == '/api/auth/me') {
              // Goes on to the telemetry interceptor and the real socket.
              return handler.next(options);
            }
            if (unreachable > 0 && options.path != '/auth/native/refresh') {
              unreachable--;
              return handler.reject(
                DioException.connectionError(
                  requestOptions: options,
                  reason: 'down',
                ),
                true,
              );
            }
            try {
              handler.resolve(await transport.fetch<dynamic>(options), true);
            } on DioException catch (error) {
              handler.reject(error, true);
            }
          },
        ),
      ],
    );
    addTearDown(controller.dispose);
  });

  test('a GET that cannot connect is sent again, twice at most', () async {
    await controller.bootstrap();
    unreachable = 2;

    final me = await controller.api!.fetchMe();

    expect(me.userId, 'u1');
    expect(slept, hasLength(2));
    expect(controller.state, HermesConnectionState.ready);
  });

  test('a GET that keeps failing to connect gives up after two retries and '
      'does not sign the user out', () async {
    await controller.bootstrap();
    unreachable = 10;

    await expectLater(controller.api!.fetchMe(), throwsA(isA<DioException>()));

    expect(unreachable, 7);
    expect(slept, hasLength(2));
    expect(controller.state, HermesConnectionState.ready);
  });

  test('a GET waiting to be sent again is dropped when the user signs out '
      'meanwhile', () async {
    await controller.bootstrap();
    unreachable = 10;
    onRetryWait = controller.signOut;

    await expectLater(
      controller.api!.fetchMe(),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );

    expect(unreachable, 9);
    expect(slept, hasLength(1));
  });

  test('every try of a GET that never connects has its own ended error '
      'span, so the retry runs behind the telemetry interceptor', () async {
    await controller.bootstrap();
    refuseAtSocket = true;

    await expectLater(controller.api!.fetchMe(), throwsA(isA<DioException>()));

    expect(tracer.spans, hasLength(3));
    for (final span in tracer.spans) {
      expect(span.ended, isTrue);
      expect(span.status, StatusCode.error);
      expect(span.attributes['error.type'], 'connectionError');
    }
    expect(slept, hasLength(2));
  });

  test('a POST that cannot connect is not sent again', () async {
    await controller.bootstrap();
    unreachable = 1;

    await expectLater(
      controller.api!.raw.authWsTicketApiAuthWsTicketPost(),
      throwsA(isA<DioException>()),
    );

    expect(unreachable, 0);
    expect(slept, isEmpty);
  });

  test('a 401 on a POST costs one refresh and one more try, then ends the '
      'session instead of looping', () async {
    await controller.bootstrap();

    await expectLater(
      controller.api!.raw.authWsTicketApiAuthWsTicketPost(),
      throwsA(isA<DioException>()),
    );
    // Whoever called asks again, as a reconnecting socket would.
    for (var i = 0; i < 5; i++) {
      await expectLater(
        controller.api!.raw.authWsTicketApiAuthWsTicketPost(),
        throwsA(isA<DioException>()),
      );
    }

    expect(server.requestsTo('POST', '/auth/native/refresh'), hasLength(1));
    expect(server.requestsTo('POST', '/api/auth/ws-ticket'), hasLength(2));
    expect(controller.state, HermesConnectionState.needsLogin);
    expect(events.named('auth.session.expired'), [
      {'cause': 'unauthorized_after_retry'},
    ]);
  });

  test('a ticket mint whose 401 ended the session leaves the gate open, so a '
      'sign-in again is not met by a wait', () async {
    await controller.bootstrap();
    final gate = TicketMintGate.of(controller.api!);
    Future<void> mint() =>
        gate.run(() => controller.api!.raw.authWsTicketApiAuthWsTicketPost());

    await expectLater(mint(), throwsA(isA<DioException>()));
    await expectLater(mint(), throwsA(isA<DioException>()));
    expect(controller.state, HermesConnectionState.needsLogin);

    // The same client survives the expiry: the gate must not hold it back.
    await expectLater(
      mint(),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
  });

  test('a refresh renews the epoch the ticket gate reads, so a wait from a '
      'lost refresh ends with the new token', () async {
    server.onRequest(
      'POST',
      '/api/auth/ws-ticket',
      (options) => options.headers['Authorization'] == 'Bearer access-2'
          ? (status: 200, body: {'ticket': 'tkt'})
          : (status: 401, body: {'detail': 'no'}),
    );
    await controller.bootstrap();
    final before = controller.api!.sessionEpoch;

    // The 401 refreshes the token and the retry is let through.
    await controller.api!.raw.authWsTicketApiAuthWsTicketPost();

    expect(controller.state, HermesConnectionState.ready);
    expect(controller.api!.sessionEpoch, isNot(before));
  });

  test('a 401 whose body stream fails still refreshes and replays', () async {
    var calls = 0;
    server.onRequest('POST', '/api/auth/ws-ticket', (_) {
      calls++;
      return calls == 1
          ? (status: 401, body: const FakeBrokenBody('{"detail":'))
          : (status: 200, body: {'ticket': 'tkt'});
    });
    await controller.bootstrap();

    final responseStatus = ResponseStatus();
    final response = await controller.api!.raw.authWsTicketApiAuthWsTicketPost(
      extra: {kResponseStatusExtra: responseStatus},
      validateStatus: (value) {
        responseStatus.value = value;
        return value != null && value >= 200 && value < 300;
      },
    );

    expect(calls, 2);
    expect(response.statusCode, 200);
  });

  test(
    'a board create whose 401 retry loses its connection is unconfirmed',
    () async {
      var calls = 0;
      server.onRequest('POST', '/api/plugins/kanban/boards', (request) {
        calls++;
        if (calls == 1) {
          return (status: 401, body: const FakeBrokenBody('{"detail":'));
        }
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        );
      });
      await controller.bootstrap();

      await expectLater(
        KanbanRepository(controller.api!)
            .createBoard(slug: 'alpha', name: 'Alpha'),
        throwsA(isA<DioException>()),
      );
      expect(calls, 2);
    },
  );

  test(
    'description writes each get one auth replay, never a second send',
    () async {
      var patches = 0;
      var describes = 0;
      server
        ..onRequest('PATCH', '/api/plugins/kanban/profiles/writer', (_) {
          patches++;
          return patches == 1
              ? (status: 401, body: {'detail': 'unauthorized'})
              : (status: 200, body: {'ok': true});
        })
        ..onRequest(
          'POST',
          '/api/plugins/kanban/profiles/writer/describe-auto',
          (_) {
            describes++;
            return describes == 1
                ? (status: 401, body: {'detail': 'unauthorized'})
                : (status: 200, body: {'ok': true});
          },
        );
      await controller.bootstrap();
      final repository = KanbanRepository(controller.api!);

      await repository.saveProfileDescription('writer', 'Notes');
      expect(await repository.generateProfileDescription('writer'), isNull);

      // One refresh and one replay per refused write; the app adds none.
      expect(server.requestsTo('POST', '/auth/native/refresh'), hasLength(2));
      expect(patches, 2);
      expect(describes, 2);
      expect(controller.state, HermesConnectionState.ready);
    },
  );

  test(
    'a description write whose auth replay loses its answer is not sent again',
    () async {
      var calls = 0;
      server.onRequest('PATCH', '/api/plugins/kanban/profiles/writer', (
        request,
      ) {
        calls++;
        if (calls == 1) {
          return (status: 401, body: {'detail': 'unauthorized'});
        }
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        );
      });
      await controller.bootstrap();

      await expectLater(
        KanbanRepository(controller.api!)
            .saveProfileDescription('writer', 'Notes'),
        throwsA(isA<DioException>()),
      );
      expect(calls, 2);
    },
  );
}
