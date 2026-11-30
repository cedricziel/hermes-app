import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show SizedBox;
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/chat/gateway/hermes_gateway_transport.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_gateway.dart';
import '../support/fake_hermes_server.dart';
import '../support/pump_chat.dart';

/// Records the handlers a mounted screen registers and names the runtime a
/// thread would have, without opening a turn.
class _RecordingTransport extends HermesGatewayTransport {
  _RecordingTransport({required super.connect});

  static const programsRuntime = 'rt-1';
  static const notesRuntime = 'rt-2';

  final handlers = <String, ServerRequestHandler>{};
  var released = 0;

  @override
  String? runtimeSessionOf(String threadId, {String? profile}) =>
      switch (threadId) {
        'stored-1' => programsRuntime,
        'stored-2' => notesRuntime,
        _ => null,
      };

  @override
  bool ownsGatewayConnection(Object connection) => true;

  @override
  void Function() registerServerRequestHandler(
    String method,
    ServerRequestHandler handler,
  ) {
    handlers[method] = handler;
    final release = super.registerServerRequestHandler(method, handler);
    return () {
      released++;
      release();
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('hermes_app/window_below');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    messenger.setMockMethodCallHandler(channel, (call) async {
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

  GatewayServerRequest request(String session) => GatewayServerRequest(
    id: 'srq-1',
    method: 'window.read',
    sessionId: session,
    params: const {},
  );

  Future<void> mount(
    WidgetTester tester,
    HermesGatewayTransport transport,
  ) async {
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
