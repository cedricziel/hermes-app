import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/desktop_bridges/desktop_bridges.dart';
import 'package:hermes_app/src/desktop_bridges/window_below.dart';
import 'package:hermes_app/src/settings/theme_controller.dart';
import 'package:hermes_app/src/telemetry/telemetry.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _RecordingTheme extends ThemeController {
  final modes = <ThemeMode>[];

  @override
  Future<void> setMode(ThemeMode mode) async {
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
      return {
        'platform': 'macos',
        'selfPid': 7,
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

  group('window.read', () {
    test('answers the window below for the shown chat', () async {
      final result = await bridges().answer(
        _request('window.read'),
        shown: true,
      );

      final answer = _answer(result);
      expect(answer['platform'], 'macos');
      expect((answer['window'] as Map)['app'], 'Browser');
      expect((answer['frontmost'] as Map)['title'], 'Docs');
      expect(result.containsKey('error'), isFalse);
    });

    test(
      'declines with 4404 when this window does not show the chat',
      () async {
        await expectLater(
          bridges().answer(_request('window.read'), shown: false),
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
        shown: true,
      );

      expect(_answer(result), {
        'error': 'Could not enumerate windows.',
        'platform': 'macos',
      });
    });

    test('a platform without the channel answers unavailable', () async {
      messenger.setMockMethodCallHandler(channel, null);
      final enumeration = await WindowBelowChannel(channel: channel).read();

      expect(enumeration, isA<WindowsUnavailable>());
      expect((enumeration as WindowsUnavailable).error, isNotEmpty);
    });
  });

  group('theme.apply', () {
    test('applies and persists a known mode', () async {
      final result = await bridges().answer(
        _request('theme.apply', params: {'mode': 'dark'}),
        shown: true,
      );

      expect(theme.modes, [ThemeMode.dark]);
      expect(_answer(result), {'success': true, 'mode': 'dark'});
    });

    test('refuses an accent without touching the appearance', () async {
      final result = await bridges().answer(
        _request('theme.apply', params: {'accent': '#ff0000'}),
        shown: true,
      );

      expect(theme.modes, isEmpty);
      expect(_answer(result)['success'], isFalse);
    });

    test('refuses an unknown mode', () async {
      final result = await bridges().answer(
        _request('theme.apply', params: {'mode': 'sepia'}),
        shown: true,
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
      'theme.pick',
    ]) {
      test('$method answers a structured failure', () async {
        final result = await bridges().answer(_request(method), shown: true);

        final answer = _answer(result);
        expect(answer['success'], isFalse);
        expect(answer['error'], isA<String>());
        expect(answer['error'], isNotEmpty);
      });
    }

    test('an unknown method is not found', () async {
      await expectLater(
        bridges().answer(_request('window.write'), shown: true),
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
      bool covered = false,
    }) => showsDesktopBridgeSession(
      requestSession: request,
      runtimeSession: runtime,
      foreground: foreground,
      visible: visible,
      routeVisible: routeVisible,
      covered: covered,
    );

    test('answers only the chat on screen, in front and unlocked', () {
      expect(shown(), isTrue);
      expect(shown(request: 'rt-2'), isFalse);
      expect(shown(runtime: null), isFalse);
      expect(shown(foreground: false), isFalse);
      expect(shown(visible: false), isFalse);
      expect(shown(routeVisible: false), isFalse);
      expect(shown(covered: true), isFalse);
    });
  });

  test('the log event carries only a bridge slug and an outcome', () async {
    await bridges().answer(_request('window.read'), shown: true);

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
