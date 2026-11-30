import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_otel/flutter_otel.dart' show Span;
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../chat/gateway/gateway_rpc_client.dart';
import '../settings/theme_controller.dart';
import '../telemetry/telemetry.dart';
import 'window_below.dart';

/// Whether this window may answer a window-owned bridge for [requestSession]:
/// the chat is the one on screen, the app is in front and unlocked.
bool showsDesktopBridgeSession({
  required String requestSession,
  required String? runtimeSession,
  required bool foreground,
  required bool visible,
  required bool routeVisible,
  required bool detailVisible,
  required bool detailReady,
  required bool covered,
  required bool authorized,
}) =>
    runtimeSession != null &&
    requestSession == runtimeSession &&
    foreground &&
    visible &&
    routeVisible &&
    detailVisible &&
    detailReady &&
    !covered &&
    authorized;

/// Answers the desktop bridges for the chat this window shows, and declines
/// the rest. Hermes only sends these to a session whose platform is `desktop`.
class DesktopBridges {
  DesktopBridges({this.theme, WindowBelowChannel? windows, this.telemetry})
    : windows = windows ?? WindowBelowChannel();

  /// The app's light/dark choice; absent only outside a full app shell (tests).
  final ThemeController? theme;

  final WindowBelowChannel windows;

  final ConnectionTelemetry? telemetry;

  Future<Map<String, Object?>> answer(
    GatewayServerRequest request, {
    required bool Function() stillShown,
  }) async {
    final bridge = _slug(request.method);
    final span = _startSpan(bridge);
    var outcome = 'failed';
    try {
      if (!stillShown()) {
        outcome = 'declined';
        throw const GatewayRpcException(
          kDesktopBridgeNotShownCode,
          kDesktopBridgeNotShownMessage,
        );
      }
      if (request.method != 'window.read' &&
          !await windows.mainWindowVisible()) {
        outcome = 'declined';
        throw const GatewayRpcException(
          kDesktopBridgeNotShownCode,
          kDesktopBridgeNotShownMessage,
        );
      }
      if (!stillShown()) {
        outcome = 'declined';
        throw const GatewayRpcException(
          kDesktopBridgeNotShownCode,
          kDesktopBridgeNotShownMessage,
        );
      }
      final (answer, answerOutcome) = switch (request.method) {
        'window.read' => (await _windowBelow(stillShown), 'answered'),
        'theme.apply' => await _theme(request.params, stillShown),
        'theme.pick' => (const {'cancelled': true}, 'answered'),
        'terminal.read' => (
          _unsupported(
            'This app has no in-app terminal pane. Terminal output appears in '
            'the chat as a process card.',
          ),
          'unsupported',
        ),
        'preview.read' || 'preview.act' => (
          _unsupported('This app has no in-app browser preview.'),
          'unsupported',
        ),
        'tour' => (
          _unsupported('This app does not run guided tours.'),
          'unsupported',
        ),
        _ => throw const GatewayRpcException(
          kGatewayMethodNotFound,
          'Method not found',
        ),
      };
      outcome = answerOutcome;
      return answer;
    } on GatewayRpcException catch (error) {
      outcome = error.code == kDesktopBridgeNotShownCode
          ? 'declined'
          : 'failed';
      rethrow;
    } on Object {
      outcome = 'failed';
      rethrow;
    } finally {
      _finish(span, bridge, outcome);
    }
  }

  Future<Map<String, Object?>> _windowBelow(bool Function() stillShown) async {
    final enumeration = await windows.read();
    // The user may have switched chats, locked the app or lost the connection
    // while the OS was enumerating. Never send window metadata for a chat that
    // stopped being the one on screen.
    if (!stillShown()) {
      throw const GatewayRpcException(
        kDesktopBridgeNotShownCode,
        kDesktopBridgeNotShownMessage,
      );
    }
    final answer = windowReadAnswer(enumeration);
    if (answer['code'] == kMainWindowNotOnScreenCode) {
      throw const GatewayRpcException(
        kDesktopBridgeNotShownCode,
        kDesktopBridgeNotShownMessage,
      );
    }
    // The native side's marker stays between the app and the bridge payload.
    answer.remove('code');
    return {'value': jsonEncode(answer)};
  }

  Future<(Map<String, Object?>, String)> _theme(
    Map<String, Object?> params,
    bool Function() stillShown,
  ) async {
    if (!stillShown()) {
      throw const GatewayRpcException(
        kDesktopBridgeNotShownCode,
        kDesktopBridgeNotShownMessage,
      );
    }
    if (params['accent'] != null || params['layout'] != null) {
      return (
        _unsupported(
          'This app has one palette and one layout. Only light, dark or '
          'system mode can be changed.',
        ),
        'unsupported',
      );
    }
    final requested = params['mode'];
    final mode = requested is String
        ? ThemeMode.values.asNameMap()[requested]
        : null;
    if (mode == null) {
      return (_unsupported('Use mode light, dark or system.'), 'unsupported');
    }
    final theme = this.theme;
    if (theme == null) {
      return (
        _unsupported('The theme is not available in this window.'),
        'unsupported',
      );
    }
    await theme.setMode(mode);
    return (
      {
        'value': jsonEncode({'success': true, 'mode': mode.name}),
      },
      'answered',
    );
  }

  Map<String, Object?> _unsupported(String error) => {
    'value': jsonEncode({'success': false, 'error': error}),
  };

  Span? _startSpan(String bridge) {
    final telemetry = this.telemetry;
    final tracer = telemetry?.tracer;
    if (telemetry == null || tracer == null) return null;
    try {
      return tracer.startSpan(
        'desktop.bridge',
        attributes: {
          ...telemetry.serverAttributes,
          'bridge': bridge,
          'platform': _platformName(),
        },
      );
    } on Object {
      return null;
    }
  }

  void _finish(Span? span, String bridge, String outcome) {
    final telemetry = this.telemetry;
    try {
      span
        ?..setAttribute('outcome', outcome)
        ..end();
    } on Object {
      // Telemetry must never break the answer.
    }
    try {
      telemetry?.events('desktop.bridge', {
        'bridge': bridge,
        'outcome': outcome,
      });
    } on Object {
      // Telemetry must never break the answer.
    }
  }

  String _platformName() => switch (defaultTargetPlatform) {
    TargetPlatform.macOS => 'macos',
    TargetPlatform.windows => 'windows',
    TargetPlatform.linux => 'linux',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.android => 'android',
    _ => 'other',
  };

  static String _slug(String method) => switch (method) {
    'window.read' => 'window.read',
    'theme.apply' || 'theme.pick' => 'theme',
    'terminal.read' => 'terminal.read',
    'preview.read' || 'preview.act' => 'preview',
    'tour' => 'tour',
    _ => 'other',
  };
}
