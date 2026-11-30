import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show SizedBox;
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/chat/gateway/hermes_gateway_transport.dart';
import 'package:hermes_app/src/profiles/chat_profiles.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_gateway.dart';
import '../support/fake_session_auth.dart';
import '../support/fake_hermes_server.dart';
import '../support/pump_chat.dart';

/// Records the handlers a mounted screen registers and names the runtime a
/// thread would have, without opening a turn.
class _RecordingTransport extends HermesGatewayTransport {
  _RecordingTransport({required super.connect});

  static const programsRuntime = 'rt-1';
  static const notesRuntime = 'rt-2';

  final handlers = <String, ServerRequestHandler>{};
  final validators = <String, ServerRequestStillApplies>{};
  final stamps = <String, ServerRequestStamp>{};
  var released = 0;

  /// Null accepts any connection; set to another object to model a connection
  /// this transport no longer owns.
  Object? owner;

  @override
  String? runtimeSessionOf(String threadId, {String? profile}) =>
      switch (threadId) {
        'stored-1' => programsRuntime,
        'stored-2' => notesRuntime,
        _ => null,
      };

  @override
  bool ownsGatewayConnection(Object connection) =>
      owner == null || identical(connection, owner);

  @override
  void Function() registerServerRequestHandler(
    String method,
    ServerRequestHandler handler, {
    ServerRequestStillApplies? stillApplies,
    ServerRequestStamp? stamp,
  }) {
    handlers[method] = handler;
    if (stillApplies != null) validators[method] = stillApplies;
    if (stamp != null) stamps[method] = stamp;
    final release = super.registerServerRequestHandler(
      method,
      handler,
      stillApplies: stillApplies,
      stamp: stamp,
    );
    return () {
      released++;
      handlers.remove(method);
      validators.remove(method);
      stamps.remove(method);
      release();
    };
  }
}

class _Profiles extends HermesProfilesRepository {
  _Profiles(super.api);

  @override
  Future<List<HermesProfile>> list({CancelToken? cancelToken}) async => const [
    HermesProfile(name: 'default'),
    HermesProfile(name: 'work'),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('hermes_app/window_below');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late FakeSessionAuth auth;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    auth = FakeSessionAuth();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'visible') return true;
      return {
        'platform': 'macos',
        'selfPid': 7,
        'selfWindowId': 1,
        'windows': [
          {
            'app': 'Hermes',
            'title': 'Hermes',
            'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
            'id': 1,
            'pid': 7,
          },
          {
            'app': 'Browser',
            'title': 'Docs',
            'bounds': {'x': 20.0, 'y': 20.0, 'width': 200.0, 'height': 200.0},
            'id': 2,
            'pid': 9,
          },
        ],
      };
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  GatewayServerRequest request(String session, {String id = 'srq-1'}) =>
      GatewayServerRequest(
        id: id,
        method: 'window.read',
        sessionId: session,
        params: const {},
      );

  Future<void> mount(
    WidgetTester tester,
    HermesGatewayTransport transport, {
    ChatProfiles? chatProfiles,
  }) async {
    final server = FakeHermesServer()
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 'stored-1', title: 'Programs'),
          sessionRow(id: 'stored-2', title: 'Notes'),
        ]),
      )
      ..on(
        'GET',
        '/api/sessions/stored-1/messages',
        messageListBody('stored-1', []),
      )
      ..on(
        'GET',
        '/api/sessions/stored-2/messages',
        messageListBody('stored-2', []),
      );
    await pumpChatScreen(
      tester,
      server: server,
      transport: transport,
      chatProfiles: chatProfiles,
      providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
      settle: false,
    );
    for (var i = 0; i < 20 && find.text('Programs').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await openThread(tester, 'Programs', settle: false);
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('a mounted chat answers a bridge for its selected session', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);

      expect(transport.handlers.keys, containsAll(desktopBridgeMethods));
      final result = await transport.handlers['window.read']!(
        request(_RecordingTransport.programsRuntime),
        transport,
      );

      final value = result['value'] as String;
      expect(value, contains('Browser'));
      expect(value, contains('Docs'));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('selecting another chat declines the bridge', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);
      await openThread(tester, 'Notes', settle: false);
      await tester.pump(const Duration(milliseconds: 100));

      await expectLater(
        transport.handlers['window.read']!(
          request(_RecordingTransport.programsRuntime),
          transport,
        ),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a profile switch in progress declines the bridge', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final profiles = ChatProfiles(_Profiles(FakeHermesServer().client().raw));
      addTearDown(profiles.dispose);
      await profiles.load();
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport, chatProfiles: profiles);

      await profiles.switchTo('work');
      // The new list is still loading: the old detail is no longer shown.
      await expectLater(
        transport.handlers['window.read']!(
          request(_RecordingTransport.programsRuntime),
          transport,
        ),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
      // Let the profile's thread list read finish before the tree goes.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a revoked owner declines the bridge', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);
      auth.allowed = false;

      await expectLater(
        transport.handlers['window.read']!(
          request(_RecordingTransport.programsRuntime),
          transport,
        ),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a rotated owner declines the bridge while requests stay on', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);
      auth.generation++;
      expect(auth.protectedRequestsAllowed, isTrue);

      await expectLater(
        transport.handlers['window.read']!(
          request(_RecordingTransport.programsRuntime),
          transport,
        ),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('an expiry during enumeration declines, recovery answers next', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);

      final gate = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'visible') return true;
        await gate.future;
        return {
          'platform': 'macos',
          'selfPid': 7,
          'selfWindowId': 1,
          'windows': [
            {
              'app': 'Hermes',
              'title': 'Hermes',
              'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
              'id': 1,
              'pid': 7,
            },
          ],
        };
      });

      final answer = transport.handlers['window.read']!(
        request(_RecordingTransport.programsRuntime),
        transport,
      );
      final declined = expectLater(
        answer,
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
      // The session expired and recovered while the OS enumerated: requests
      // are allowed again, only the generation moved. Nothing else changed,
      // so the captured generation is the only reason to decline.
      auth.expired = true;
      auth.allowed = false;
      auth.expiry++;
      auth.expired = false;
      auth.allowed = true;
      gate.complete();
      await declined;

      final next = await transport.handlers['window.read']!(
        request(_RecordingTransport.programsRuntime, id: 'srq-2'),
        transport,
      );
      expect(next['value'], isA<String>());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a replay cannot outlive the expiry its answer was made under', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);

      final stamp = transport.stamps['window.read']!();
      auth.expiry++;
      expect(auth.protectedRequestsAllowed, isTrue);

      expect(
        transport.validators['window.read']!(
          request(_RecordingTransport.programsRuntime),
          stamp,
        ),
        isFalse,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a connection the transport lost declines the bridge', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);
      transport.owner = Object();

      await expectLater(
        transport.handlers['window.read']!(
          request(_RecordingTransport.programsRuntime),
          transport,
        ),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a phone build registers no bridge', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);

      expect(transport.handlers, isEmpty);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a disposed chat declines the bridge', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final transport = _RecordingTransport(connect: FakeGateway().connect);
      addTearDown(transport.close);
      await mount(tester, transport);
      final handler = transport.handlers['window.read']!;
      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      expect(transport.released, greaterThan(0));
      await expectLater(
        handler(request(_RecordingTransport.programsRuntime), transport),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
