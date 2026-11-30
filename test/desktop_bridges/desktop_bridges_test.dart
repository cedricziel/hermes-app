import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_otel/flutter_otel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/desktop_bridges/desktop_bridges.dart';
import 'package:hermes_app/src/desktop_bridges/window_below.dart';
import 'package:hermes_app/src/settings/theme_controller.dart';
import 'package:hermes_app/src/telemetry/suspension_marking_tracer.dart';
import 'package:hermes_app/src/telemetry/telemetry.dart';

import '../support/recording_tracer.dart';

import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _RecordingTheme extends ThemeController {
  final modes = <ThemeMode>[];
  Completer<void>? gate;

  @override
  Future<void> setMode(ThemeMode mode) async {
    final gate = this.gate;
    if (gate != null) await gate.future;
    modes.add(mode);
  }
}

GatewayServerRequest _request(
  String method, {
  Map<String, Object?> params = const {},
  String sessionId = 'rt-1',
}) => GatewayServerRequest(
  id: 'srq-1',
  method: method,
  sessionId: sessionId,
  params: params,
);

Map<String, Object?> _answer(Map<String, Object?> result) =>
    jsonDecode(result['value']! as String) as Map<String, Object?>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('hermes_app/window_below');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _RecordingTheme theme;
  late List<(String, Map<String, Object>)> events;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    theme = _RecordingTheme();
    events = [];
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

  DesktopBridges bridges() => DesktopBridges(
    theme: theme,
    windows: WindowBelowChannel(channel: channel),
    telemetry: ConnectionTelemetry(
      events: (name, [attributes = const {}]) {
        events.add((name, attributes));
      },
    ),
  );

  test('a missing main window carries the stable decline code', () {
    final answer = windowReadAnswer(
      const WindowsEnumerated(
        platform: 'macos',
        selfPid: 7,
        selfWindowId: 9,
        windows: [
          WindowInfo(
            app: 'Hermes',
            title: 'Conversation',
            bounds: WindowBounds(x: 0, y: 0, width: 100, height: 100),
            id: 3,
            pid: 7,
          ),
        ],
      ),
    );

    expect(answer['code'], kMainWindowNotOnScreenCode);
    expect(answer['error'], kMainWindowNotOnScreen);
  });

  group('window.read', () {
    test('answers the window below for the shown chat', () async {
      final result = await bridges().answer(
        _request('window.read'),
        stillShown: () => true,
      );

      final answer = _answer(result);
      expect(answer['platform'], 'macos');
      final window = answer['window'] as Map;
      expect(window.keys.toSet(), {'app', 'title', 'bounds', 'id', 'pid'});
      expect(window['app'], 'Browser');
      expect(answer['frontmost'], {'app': 'Browser', 'title': 'Docs'});
      expect(result.containsKey('error'), isFalse);
    });

    test(
      'declines with 4404 when this window does not show the chat',
      () async {
        await expectLater(
          bridges().answer(_request('window.read'), stillShown: () => false),
          throwsA(
            isA<GatewayRpcException>().having(
              (error) => error.code,
              'code',
              kDesktopBridgeNotShownCode,
            ),
          ),
        );
      },
    );

    test('an OS failure is part of the answer, not an exception', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        return {'platform': 'macos', 'error': 'Could not enumerate windows.'};
      });

      final result = await bridges().answer(
        _request('window.read'),
        stillShown: () => true,
      );

      expect(_answer(result), {
        'error': 'Could not enumerate windows.',
        'platform': 'macos',
      });
    });

    test('a reworded hidden-window answer still declines', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'visible') return true;
        return {
          'platform': 'macos',
          'error': 'Main window is not on this Space.',
          'code': kMainWindowNotOnScreenCode,
        };
      });

      await expectLater(
        bridges().answer(_request('window.read'), stillShown: () => true),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
    });

    test('a chat switched during enumeration is declined', () async {
      final gate = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        await gate.future;
        return {
          'platform': 'macos',
          'selfPid': 7,
          'selfWindowId': 1,
          'windows': [
            {
              'app': 'Hermes',
              'title': 'Main',
              'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
              'id': 1,
              'pid': 7,
            },
            {
              'app': 'Browser',
              'title': 'Docs',
              'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
              'id': 2,
              'pid': 9,
            },
          ],
        };
      });
      var shown = true;

      final answer = bridges().answer(
        _request('window.read'),
        stillShown: () => shown,
      );
      shown = false;
      gate.complete();

      await expectLater(
        answer,
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
    });

    test(
      'the main window, not a conversation window, decides the geometry',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          return {
            'platform': 'macos',
            'selfPid': 7,
            'selfWindowId': 1,
            'windows': [
              {
                'app': 'Hermes',
                'title': 'Conversation',
                'bounds': {
                  'x': 500.0,
                  'y': 500.0,
                  'width': 100.0,
                  'height': 100.0,
                },
                'id': 3,
                'pid': 7,
              },
              {
                'app': 'Hermes',
                'title': 'Main',
                'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
                'id': 1,
                'pid': 7,
              },
              {
                'app': 'Browser',
                'title': 'Docs',
                'bounds': {
                  'x': 20.0,
                  'y': 20.0,
                  'width': 200.0,
                  'height': 200.0,
                },
                'id': 2,
                'pid': 9,
              },
            ],
          };
        });

        final answer = _answer(
          await bridges().answer(
            _request('window.read'),
            stillShown: () => true,
          ),
        );

        expect((answer['window'] as Map)['app'], 'Browser');
      },
    );

    test('a missing main-window id answers unavailable', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        return {
          'platform': 'macos',
          'selfPid': 7,
          'windows': [
            {
              'app': 'Hermes',
              'title': 'Main',
              'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
              'id': 1,
              'pid': 7,
            },
          ],
        };
      });

      final answer = _answer(
        await bridges().answer(_request('window.read'), stillShown: () => true),
      );

      expect(answer['error'], isA<String>());
      expect(answer['window'], isNull);
    });

    test('a main window missing from the list answers unavailable', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        return {
          'platform': 'macos',
          'selfPid': 7,
          'selfWindowId': 9,
          'windows': [
            {
              'app': 'Hermes',
              'title': 'Conversation',
              'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
              'id': 3,
              'pid': 7,
            },
          ],
        };
      });

      await expectLater(
        bridges().answer(_request('window.read'), stillShown: () => true),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kDesktopBridgeNotShownCode,
          ),
        ),
      );
    });

    test('a platform without the channel answers unavailable', () async {
      messenger.setMockMethodCallHandler(channel, null);
      final enumeration = await WindowBelowChannel(channel: channel).read();

      expect(enumeration, isA<WindowsUnavailable>());
      expect((enumeration as WindowsUnavailable).error, isNotEmpty);
    });
  });

  test('a hidden main window declines every bridge', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'visible') return false;
      return {
        'platform': 'macos',
        'selfPid': 7,
        'selfWindowId': 1,
        'windows': [
          {
            'app': 'Hermes',
            'title': 'Main',
            'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
            'id': 1,
            'pid': 7,
          },
        ],
      };
    });

    await expectLater(
      bridges().answer(
        _request('theme.apply', params: {'mode': 'dark'}),
        stillShown: () => true,
      ),
      throwsA(
        isA<GatewayRpcException>().having(
          (error) => error.code,
          'code',
          kDesktopBridgeNotShownCode,
        ),
      ),
    );
    expect(theme.modes, isEmpty);
  });

  test('a macOS visibility failure declines the bridge', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'visible') {
        throw PlatformException(code: 'visibility_unavailable');
      }
      return {
        'platform': 'macos',
        'selfPid': 7,
        'selfWindowId': 1,
        'windows': [
          {
            'app': 'Hermes',
            'title': 'Main',
            'bounds': {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 100.0},
            'id': 1,
            'pid': 7,
          },
        ],
      };
    });

    await expectLater(
      bridges().answer(
        _request('theme.apply', params: {'mode': 'dark'}),
        stillShown: () => true,
      ),
      throwsA(
        isA<GatewayRpcException>().having(
          (error) => error.code,
          'code',
          kDesktopBridgeNotShownCode,
        ),
      ),
    );
    expect(theme.modes, isEmpty);
  });

  group('theme.apply', () {
    test('applies and persists a known mode', () async {
      final result = await bridges().answer(
        _request('theme.apply', params: {'mode': 'dark'}),
        stillShown: () => true,
      );

      expect(theme.modes, [ThemeMode.dark]);
      expect(_answer(result), {'success': true, 'mode': 'dark'});
    });

    test('acknowledges only after the preference write', () async {
      final gate = Completer<void>();
      theme.gate = gate;
      var done = false;
      final answer = bridges().answer(
        _request('theme.apply', params: {'mode': 'dark'}),
        stillShown: () => true,
      );
      unawaited(answer.then((_) => done = true));
      await pumpEventQueue();

      expect(done, isFalse);
      expect(theme.modes, isEmpty);

      gate.complete();
      final result = await answer;

      expect(done, isTrue);
      expect(theme.modes, [ThemeMode.dark]);
      expect(_answer(result), {'success': true, 'mode': 'dark'});
    });

    test('refuses an accent even with a valid mode', () async {
      final result = await bridges().answer(
        _request('theme.apply', params: {'mode': 'dark', 'accent': '#ff0000'}),
        stillShown: () => true,
      );

      expect(theme.modes, isEmpty);
      expect(_answer(result)['success'], isFalse);
    });

    test('refuses a layout even with a valid mode', () async {
      final result = await bridges().answer(
        _request('theme.apply', params: {'mode': 'dark', 'layout': 'wide'}),
        stillShown: () => true,
      );

      expect(theme.modes, isEmpty);
      expect(_answer(result)['success'], isFalse);
    });

    test('refuses an unknown mode', () async {
      final result = await bridges().answer(
        _request('theme.apply', params: {'mode': 'sepia'}),
        stillShown: () => true,
      );

      expect(theme.modes, isEmpty);
      expect(_answer(result)['success'], isFalse);
    });
  });

  group('bridges without a pane', () {
    for (final method in [
      'terminal.read',
      'preview.read',
      'preview.act',
      'tour',
    ]) {
      test('$method answers a structured failure', () async {
        final result = await bridges().answer(
          _request(method),
          stillShown: () => true,
        );

        final answer = _answer(result);
        expect(answer['success'], isFalse);
        expect(answer['error'], isA<String>());
        expect(answer['error'], isNotEmpty);
      });
    }

    test('theme.pick answers a cancel the pinned schema accepts', () async {
      final result = await bridges().answer(
        _request('theme.pick', params: {'picker': 'mode'}),
        stillShown: () => true,
      );

      expect(result, const {'cancelled': true});
    });

    test('an unknown method is not found', () async {
      await expectLater(
        bridges().answer(_request('window.write'), stillShown: () => true),
        throwsA(
          isA<GatewayRpcException>().having(
            (error) => error.code,
            'code',
            kGatewayMethodNotFound,
          ),
        ),
      );
    });
  });

  group('shown gate', () {
    bool shown({
      String request = 'rt-1',
      String? runtime = 'rt-1',
      bool foreground = true,
      bool visible = true,
      bool routeVisible = true,
      bool detailVisible = true,
      bool detailReady = true,
      bool covered = false,
      bool authorized = true,
    }) => showsDesktopBridgeSession(
      requestSession: request,
      runtimeSession: runtime,
      foreground: foreground,
      visible: visible,
      routeVisible: routeVisible,
      detailVisible: detailVisible,
      detailReady: detailReady,
      covered: covered,
      authorized: authorized,
    );

    test('answers only the chat on screen, in front and unlocked', () {
      expect(shown(), isTrue);
      expect(shown(request: 'rt-2'), isFalse);
      expect(shown(runtime: null), isFalse);
      expect(shown(foreground: false), isFalse);
      expect(shown(visible: false), isFalse);
      expect(shown(routeVisible: false), isFalse);
      expect(shown(detailVisible: false), isFalse);
      expect(shown(detailReady: false), isFalse);
      expect(shown(covered: true), isFalse);
      expect(shown(authorized: false), isFalse);
    });
  });

  test('the span carries the bridge, outcome and a bounded platform', () async {
    final tracer = RecordingTracer();
    final bridges = DesktopBridges(
      theme: theme,
      windows: WindowBelowChannel(channel: channel),
      telemetry: ConnectionTelemetry(
        tracer: tracer,
        serverAttributes: const {'hermes.server.version': '1.2.3'},
      ),
    );

    await bridges.answer(_request('window.read'), stillShown: () => true);

    final span = tracer.spans.single;
    expect(span.name, 'desktop.bridge');
    expect(span.attributes, {
      'hermes.server.version': '1.2.3',
      'bridge': 'window.read',
      'platform': 'android',
      'outcome': 'answered',
    });
  });

  test(
    'production wiring adds the server attributes to the exported log',
    () async {
      final trail = BreadcrumbTrail();
      final exported = <(String, Map<String, Object?>)>[];
      final telemetry = buildConnectionTelemetry(
        logger: _RecordingLogger(exported),
        tracer: RecordingTracer(),
        suspensions: AppSuspensions.manual(),
        breadcrumbs: trail,
        serverAttributes: const {'hermes.server.version': '1.2.3'},
      );

      await DesktopBridges(
        theme: theme,
        windows: WindowBelowChannel(channel: channel),
        telemetry: telemetry,
      ).answer(_request('window.read'), stillShown: () => true);

      expect(trail.recent.single.attributes, {
        'bridge': 'window.read',
        'outcome': 'answered',
      });
      expect(exported.single.$2, {
        'hermes.server.version': '1.2.3',
        'bridge': 'window.read',
        'outcome': 'answered',
      });
    },
  );

  test('the log event carries only a bridge slug and an outcome', () async {
    await bridges().answer(_request('window.read'), stillShown: () => true);

    expect(events, hasLength(1));
    expect(events.single.$1, 'desktop.bridge');
    expect(events.single.$2, {'bridge': 'window.read', 'outcome': 'answered'});
    for (final (_, attributes) in events) {
      final text = attributes.values.join(' ');
      expect(text, isNot(contains('Browser')));
      expect(text, isNot(contains('Docs')));
      expect(text, isNot(contains('7')));
    }
  });
}

class _RecordingLogger extends Logger {
  _RecordingLogger(this.records);

  final List<(String, Map<String, Object?>)> records;

  @override
  void emit(LogRecord record) => records.add((record.body, record.attributes));
}
