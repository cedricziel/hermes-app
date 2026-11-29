import 'dart:convert';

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
  required bool covered,
}) =>
    runtimeSession != null &&
    requestSession == runtimeSession &&
    foreground &&
    visible &&
    routeVisible &&
    !covered;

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
    required bool shown,
  }) async {
    final bridge = _slug(request.method);
    final span = _startSpan(bridge);
    var outcome = 'failed';
    try {
      if (!shown) {
        outcome = 'declined';
        throw const GatewayRpcException(
          kDesktopBridgeNotShownCode,
          kDesktopBridgeNotShownMessage,
        );
      }
      final (answer, answerOutcome) = switch (request.method) {
        'window.read' => (await _windowBelow(), 'answered'),
        'theme.apply' => await _theme(request.params),
        'theme.pick' => (
          _unsupported(
            'Theme picking is not available here. Call set_theme with mode '
            'light, dark or system instead.',
          ),
          'unsupported',
        ),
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

  Future<Map<String, Object?>> _windowBelow() async {
    final enumeration = await windows.read();
    return {'value': jsonEncode(windowReadAnswer(enumeration))};
  }

  Future<(Map<String, Object?>, String)> _theme(
    Map<String, Object?> params,
  ) async {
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
        attributes: {...telemetry.serverAttributes, 'bridge': bridge},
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

  static String _slug(String method) => switch (method) {
    'window.read' => 'window.read',
    'theme.apply' || 'theme.pick' => 'theme',
    'terminal.read' => 'terminal.read',
    'preview.read' || 'preview.act' => 'preview',
    'tour' => 'tour',
    _ => 'other',
  };
}
