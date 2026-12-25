import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/models/hermes_session.dart';
import 'package:hermes_app/src/screens/server_setup_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/memory_token_store.dart';
import 'support/recorded_events.dart';

/// A gated dashboard whose `/api/auth/me` answers 503, so the stored-session
/// check fails without the tokens being rejected. With [statusFails] the
/// `/api/status` probe answers 503 as well.
Future<HttpServer> _startFlakyDashboard({bool statusFails = false}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) {
    final (status, body) = switch (request.uri.path) {
      '/api/status' when statusFails => (503, {'detail': 'unavailable'}),
      '/api/status' => (200, {'auth_required': true}),
      '/api/auth/providers' => (200, {'providers': <Object?>[]}),
      _ => (503, {'detail': 'unavailable'}),
    };
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body))
      ..close();
  });
  return server;
}

void main() {
  setUp(() {
    // The widget test binding otherwise answers every HTTP request with 400.
    HttpOverrides.global = null;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  Future<void> pumpSetup(WidgetTester tester, AuthController auth) {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      ChangeNotifierProvider<AuthController>.value(
        value: auth,
        child: const MaterialApp(home: ServerSetupScreen()),
      ),
    );
  }

  String fieldText(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('starts empty on a first launch', (tester) async {
    final auth = AuthController(tokenStore: MemoryTokenStore());
    await tester.runAsync(auth.bootstrap);

    await pumpSetup(tester, auth);

    expect(auth.state, HermesConnectionState.needsServerUrl);
    expect(fieldText(tester), isEmpty);
  });

  testWidgets('asks for a URL keyboard whose return key submits', (
    tester,
  ) async {
    final auth = AuthController(tokenStore: MemoryTokenStore());
    await tester.runAsync(auth.bootstrap);

    await pumpSetup(tester, auth);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.keyboardType, TextInputType.url);
    expect(field.textInputAction, TextInputAction.go);
  });

  testWidgets('keeps Connect reachable on a short screen with the keyboard '
      'up', (tester) async {
    final auth = AuthController(tokenStore: MemoryTokenStore());
    await tester.runAsync(auth.bootstrap);
    tester.view.physicalSize = const Size(375, 560);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>.value(
        value: auth,
        child: const MaterialApp(home: ServerSetupScreen()),
      ),
    );

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Connect'));
    await tester.pump();
    final bottom = tester.getBottomLeft(find.text('Connect')).dy;
    expect(bottom, lessThanOrEqualTo(560 - 300));
  });

  testWidgets('says the app is not affiliated with Nous Research', (
    tester,
  ) async {
    final auth = AuthController(tokenStore: MemoryTokenStore());
    addTearDown(auth.dispose);
    await pumpSetup(tester, auth);
    expect(
      find.textContaining('not affiliated with or endorsed by Nous Research'),
      findsOneWidget,
    );
  });

  testWidgets('offers a way to report a bug', (tester) async {
    final auth = AuthController(tokenStore: MemoryTokenStore());
    await tester.runAsync(auth.bootstrap);

    await pumpSetup(tester, auth);

    expect(find.text('Report a bug'), findsOneWidget);
  });

  testWidgets('is prefilled with the saved server after a failed session '
      'check', (tester) async {
    final dashboard = (await tester.runAsync(_startFlakyDashboard))!;
    addTearDown(() => dashboard.close(force: true));
    final url = 'http://127.0.0.1:${dashboard.port}';
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'hermes.server_base_url': url,
        });
    final auth = AuthController(
      tokenStore: MemoryTokenStore(
        const HermesSession(
          accessToken: 'a',
          refreshToken: 'r',
          expiresAt: 0,
          provider: 'oidc',
          userId: 'u1',
        ),
      ),
    );
    await tester.runAsync(auth.bootstrap);

    await pumpSetup(tester, auth);

    expect(auth.state, HermesConnectionState.connectionError);
    expect(fieldText(tester), url);
  });

  Future<void> restoreAndExpectSetupWith(
    WidgetTester tester,
    String url,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'hermes.server_base_url': url,
        });
    final auth = AuthController(tokenStore: MemoryTokenStore());
    await tester.runAsync(auth.bootstrap);

    await pumpSetup(tester, auth);

    expect(auth.state, HermesConnectionState.connectionError);
    expect(fieldText(tester), url);
  }

  testWidgets('is prefilled with the saved server when the status probe '
      'fails', (tester) async {
    final dashboard = (await tester.runAsync(
      () => _startFlakyDashboard(statusFails: true),
    ))!;
    addTearDown(() => dashboard.close(force: true));

    await restoreAndExpectSetupWith(
      tester,
      'http://127.0.0.1:${dashboard.port}',
    );
  });

  testWidgets('is prefilled with the saved server when it is unreachable', (
    tester,
  ) async {
    final closed = (await tester.runAsync(_startFlakyDashboard))!;
    final url = 'http://127.0.0.1:${closed.port}';
    await tester.runAsync(() => closed.close(force: true));

    await restoreAndExpectSetupWith(tester, url);
  });

  testWidgets('submitting again while connecting sends nothing', (
    tester,
  ) async {
    final hanging = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    hanging.listen((_) {});
    final events = RecordedEvents();
    final auth = AuthController(
      tokenStore: MemoryTokenStore(),
      telemetry: events.connection,
    );
    await tester.runAsync(auth.bootstrap);
    await pumpSetup(tester, auth);

    await tester.enterText(
      find.byType(TextField),
      'http://127.0.0.1:${hanging.port}',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(auth.state, HermesConnectionState.connecting);
    await tester.showKeyboard(find.byType(TextField));
    await tester.testTextInput.receiveAction(TextInputAction.done);

    expect(
      events.named('auth.state').where((e) => e['state'] == 'connecting'),
      hasLength(1),
    );
    await tester.runAsync(() => hanging.close(force: true));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('asks before connecting to a public host over http://', (
    tester,
  ) async {
    final events = RecordedEvents();
    final auth = AuthController(
      tokenStore: MemoryTokenStore(),
      telemetry: events.connection,
    );
    await tester.runAsync(auth.bootstrap);
    await pumpSetup(tester, auth);

    await tester.enterText(find.byType(TextField), 'http://hermes.example.com');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.text('Connect without encryption?'), findsOneWidget);
    expect(find.textContaining('hermes.example.com is not'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Connect without encryption?'), findsNothing);
    expect(auth.state, HermesConnectionState.needsServerUrl);
    expect(
      events.named('auth.state').where((e) => e['state'] == 'connecting'),
      isEmpty,
    );
  });

  testWidgets('connects to a public http:// address once accepted', (
    tester,
  ) async {
    final events = RecordedEvents();
    final auth = AuthController(
      tokenStore: MemoryTokenStore(),
      telemetry: events.connection,
    );
    await tester.runAsync(auth.bootstrap);
    await pumpSetup(tester, auth);

    await tester.enterText(find.byType(TextField), 'http://hermes.invalid');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect Anyway'));
    await tester.pump();

    expect(
      events.named('auth.state').where((e) => e['state'] == 'connecting'),
      hasLength(1),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('connects to a LAN http:// address without asking', (
    tester,
  ) async {
    final hanging = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    hanging.listen((_) {});
    final auth = AuthController(tokenStore: MemoryTokenStore());
    await tester.runAsync(auth.bootstrap);
    await pumpSetup(tester, auth);

    await tester.enterText(
      find.byType(TextField),
      'http://127.0.0.1:${hanging.port}',
    );
    await tester.tap(find.text('Connect'));
    await tester.pump();

    expect(find.text('Connect without encryption?'), findsNothing);
    expect(auth.state, HermesConnectionState.connecting);
    await tester.runAsync(() => hanging.close(force: true));
    await tester.pump(const Duration(seconds: 10));
  });
}
