import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/chat/chat_screen.dart';
import 'package:hermes_app/src/server_care/hermes_update_run.dart';
import 'package:hermes_app/src/server_care/server_check_page.dart';
import 'package:hermes_app/src/server_care/server_logs_page.dart';
import 'package:hermes_app/src/server_care/widgets/server_split_view.dart';
import 'package:hermes_app/src/server_care/update_page.dart';
import 'package:hermes_app/src/server_care/usage_page.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';
import 'package:hermes_app/src/chat/gateway/hermes_gateway_transport.dart'
    show GatewayConnect;
import 'package:hermes_app/src/shell/app_shell.dart';
import 'package:hermes_app/src/theme/app_icons.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../widgetbook/catalog_auth.dart';
import '../server_care/server_care_fixtures.dart';
import '../support/fake_device_authenticator.dart';
import '../support/fake_gateway.dart';
import '../support/fake_hermes_server.dart';
import '../support/find_app_icon.dart';
import '../support/screenshot_recorder.dart';
import '../support/workflow_app.dart' show letSocketsIdle;
import '../support/test_localizations.dart';
import '../support/tooltip_finder.dart';

import 'package:hermes_app/src/server_care/widgets/server_attention_dot.dart'
    show ServerMenuItemLabel;

/// Server care through the real shell: the account menu's Server entry with
/// its attention dot (phone) or the sidebar row with its caption (Mac), the
/// status, the Update page, Usage, Logs and the server check, in light and dark.
void main() {
  late FakeHermesServer server;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/profiles',
        profileListBody([profileRow(name: 'default', isDefault: true)]),
      )
      ..on('GET', '/api/profiles/active', activeProfileBody(active: 'default'))
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([sessionRow(id: 'd1', title: 'Plan the release')]),
      )
      ..on('GET', '/api/mcp/servers', mcpServerListBody([]))
      ..on('GET', '/api/status', {
        ...statusHealthy(),
        'gateway_running': false,
        'gateway_state': 'stopped',
        'disk': {'pressure': 'elevated', 'free_mb': 8600, 'used_percent': 91.0},
      })
      ..on('GET', '/api/hermes/update/check', updateCheckBehind())
      ..on('GET', '/api/analytics/usage', usage30())
      ..on('GET', '/api/logs', {'file': 'errors', 'lines': logsErrors})
      ..on('POST', '/api/ops/doctor', {'ok': true, 'pid': 1, 'name': 'doctor'})
      ..on('GET', '/api/actions/doctor/status', {
        'name': 'doctor',
        'running': false,
        'exit_code': 1,
        'pid': 1,
        'lines': [
          '=== doctor started 2026-11-14 09:00:00 ===',
          ...doctorProblems.where((l) => !l.contains('something unexpected')),
        ],
      });
  });

  /// A `billing.state` answer for a usage-window plan, with reset instants a
  /// little ahead of now so the compact copy is stable.
  Map<String, Object?> allowanceState({bool keepGoing = false}) {
    final now = DateTime.now().toUtc();
    int at(Duration d) => now.add(d).millisecondsSinceEpoch;
    return {
      'ok': true,
      'logged_in': true,
      'keep_going_on_credits': keepGoing,
      'plan_usage': {
        'kind': 'usage_window',
        'plan': 'Hermes Max',
        'gauges': [
          {
            'label': 'day',
            'left_fraction': 0.24,
            'style': 'red',
            'resets_at_ms': at(const Duration(hours: 5, minutes: 31)),
            'scope': 'all',
            'title': '',
          },
          {
            'label': 'week',
            'left_fraction': 0.55,
            'style': 'yellow',
            'resets_at_ms': at(const Duration(days: 2, hours: 3, minutes: 1)),
            'scope': 'all',
            'title': '',
          },
          {
            'label': 'top_tier',
            'left_fraction': 0,
            'style': 'red',
            'resets_at_ms': at(const Duration(days: 12, minutes: 1)),
            'scope': 'top_tier',
            'title': 'Monthly large-model',
          },
        ],
        'paused_reason': null,
        'credits_pay': true,
      },
    };
  }

  /// The shell's socket, answering the two billing methods the Usage page
  /// reads.
  FakeGateway allowanceGateway({bool keepGoing = false}) {
    final gateway = FakeGateway();
    var on = keepGoing;
    gateway.handlers['billing.state'] = (_) => allowanceState(keepGoing: on);
    gateway.handlers['billing.keep_going_on_credits'] = (params) {
      on = params['enabled'] as bool? ?? on;
      return {'ok': true};
    };
    return gateway;
  }

  Finder keepGoingSwitch() => find.descendant(
    of: find.byKey(const Key('usage-allowances-keep-going')),
    matching: find.byType(Switch),
  );

  /// Lets the fake server answer (it runs on real time) and the screen draw.
  Future<void> answered(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pumpShell(
    WidgetTester tester,
    ScreenshotRecorder shots, {
    required Size size,
    required TargetPlatform platform,
    required Brightness brightness,
    Locale? locale,
    GatewayConnect? gatewayConnect,
  }) async {
    await shots.start(tester, size);
    // The status is not read until App Lock has loaded its setting.
    final lock = AppLockController(authenticator: FakeDeviceAuthenticator());
    addTearDown(lock.dispose);
    await tester.runAsync(lock.load);
    final auth = CatalogAuth(server: server, gated: true);
    addTearDown(auth.dispose);
    final theme = brightness == Brightness.dark
        ? buildHermesDarkTheme(platform: platform)
        : buildHermesLightTheme(platform: platform);
    await tester.pumpWidget(
      shots.frame(
        withAppProviders(
          auth,
          lock: lock,
          MaterialApp(
            builder: (_, child) => AppThemeScopes(child: child!),
            debugShowCheckedModeBanner: false,
            locale: locale,
            localizationsDelegates: kTestLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: withScreenshotFont(theme),
            home: AppShell(gatewayConnect: gatewayConnect),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await answered(tester);
  }

  Future<void> back(WidgetTester tester) async {
    tester.state<NavigatorState>(find.byType(Navigator).last).pop();
    await tester.pump(const Duration(milliseconds: 600));
  }

  /// Opens the Server screen's [label] row from the middle of the screen.
  Future<void> openTool(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      find.text(label),
      300,
      scrollable: find
          .ancestor(
            of: find.text('Messaging gateway'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.text(label));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 600));
    await answered(tester);
  }

  /// Opens the Server screen from the account menu, as on a phone-less
  /// shell with a sidebar footer.
  Future<void> openServerFromAccount(WidgetTester tester) async {
    await tester.tap(find.tooltip('Account'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.textContaining('Server').first);
    await tester.pump(const Duration(milliseconds: 600));
    await answered(tester);
  }

  /// Taps a row of the Server list beside its page.
  Future<void> tapRow(WidgetTester tester, String label) async {
    final row = find.descendant(
      of: find.byType(GroupedRow),
      matching: find.text(label),
    );
    await tester.scrollUntilVisible(
      row,
      300,
      // The list on the left: the first one in the tree.
      scrollable: find
          .descendant(
            of: find.byType(GroupedListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(row);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 600));
    await answered(tester);
  }

  Future<void> openUsage(WidgetTester tester, ScreenshotRecorder shots) async {
    await openTool(tester, 'Usage');
    await shots.capture(tester, 'usage');
  }

  /// Logs and the server check, each opened from the Server screen and left
  /// again.
  Future<void> logsAndCheck(
    WidgetTester tester,
    ScreenshotRecorder shots,
  ) async {
    await openTool(tester, 'Logs');
    await shots.capture(tester, 'logs');
    expect(find.text('Telegram failed'), findsOneWidget);
    await back(tester);

    await openTool(tester, 'Run a check');
    await shots.capture(tester, 'check-before');
    expect(find.text('Check Hermes for problems'), findsOneWidget);
    await tester.tap(find.text('Run check'));
    await tester.pump(const Duration(milliseconds: 600));
    await answered(tester);
    await shots.capture(tester, 'check-result');
    expect(find.text('1 problem and 1 warning'), findsOneWidget);
    await back(tester);
    // The row now says what the check found.
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.text('1 problem and 1 warning · checked just now'),
      findsOneWidget,
    );
  }

  for (final (name, brightness) in [
    ('phone', Brightness.light),
    ('phone-dark', Brightness.dark),
  ]) {
    testWidgets('$name: account menu, status, update and usage', (
      tester,
    ) async {
      final shots = ScreenshotRecorder('server-care-$name');
      final gateway = allowanceGateway();
      await pumpShell(
        tester,
        shots,
        size: const Size(390, 844),
        platform: TargetPlatform.android,
        brightness: brightness,
        gatewayConnect: gateway.connect,
      );
      await tester.tap(findAppIcon(AppIcons.menu).first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      // The drawer's account button carries the attention dot.
      await shots.capture(tester, 'drawer');
      await tester.tap(find.tooltip('Account'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await shots.capture(tester, 'account-menu');
      expect(find.text('Server · needs attention'), findsOneWidget);

      await tester.ensureVisible(find.text('Server · needs attention'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Server · needs attention'));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'status');
      expect(find.text('The messaging gateway is off'), findsOneWidget);

      await tester.tap(find.textContaining('Update available'));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'update');
      expect(find.text("What's new"), findsOneWidget);
      await back(tester);

      await openUsage(tester, shots);
      expect(find.text('Allowances · Hermes Max'), findsOneWidget);
      expect(find.text('This week'), findsOneWidget);
      expect(gateway.requestOf('billing.state')['params'], {
        'profile': 'default',
      });
      await back(tester);
      await logsAndCheck(tester, shots);
      await letSocketsIdle(tester);
    });
  }

  Map<String, dynamic> gatewayStatus({
    required bool running,
    String? state,
    Object? shared,
  }) => {
    ...statusHealthy(),
    'gateway_running': running,
    'gateway_state': state ?? (running ? 'running' : 'stopped'),
    'active_agents': running ? 2 : 0,
    'gateway_shared_with': ?shared,
  };

  Map<String, dynamic> action(String name, {required bool running}) => {
    'name': name,
    'running': running,
    'exit_code': running ? null : 0,
    'pid': 1,
    'lines': ['=== $name started 2026-11-14 09:00:00 ===', 'ok'],
  };

  Future<void> openServer(
    WidgetTester tester, {
    String accountTooltip = 'Account',
  }) async {
    await tester.tap(findAppIcon(AppIcons.menu).first);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.tooltip(accountTooltip));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    // The account menu's server row, which says "Server" or "Server · needs
    // attention" and reads in German too.
    final serverRow = find.descendant(
      of: find.byType(ServerMenuItemLabel),
      matching: find.byType(Text),
    );
    await tester.ensureVisible(serverRow);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(serverRow);
    await tester.pump(const Duration(milliseconds: 600));
    await answered(tester);
  }

  /// Runs the fake clock and the fake server until [text] is on screen.
  Future<void> until(WidgetTester tester, String text) async {
    for (var i = 0; i < 40 && find.text(text).evaluate().isEmpty; i++) {
      await answered(tester);
      await tester.pump(const Duration(seconds: 2));
    }
    await answered(tester);
  }

  testWidgets('phone: restart the gateway, with the question, to done', (
    tester,
  ) async {
    final shots = ScreenshotRecorder('server-care-gateway-restart');
    server
      ..on('GET', '/api/status', {
        ...gatewayStatus(running: true, shared: ['default', 'work']),
        'disk': {'pressure': 'elevated', 'free_mb': 8600, 'used_percent': 91.0},
      })
      ..on('POST', '/api/gateway/restart', {
        'ok': true,
        'pid': 1,
        'name': 'gateway-restart',
      })
      ..on(
        'GET',
        '/api/actions/gateway-restart/status',
        action('gateway-restart', running: true),
      );
    await pumpShell(
      tester,
      shots,
      size: const Size(390, 844),
      platform: TargetPlatform.android,
      brightness: Brightness.light,
    );
    await openServer(tester);
    await tester.scrollUntilVisible(
      find.text('Restart gateway'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await shots.capture(tester, 'gateway-idle');

    await tester.tap(find.text('Restart gateway'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await shots.capture(tester, 'question');
    expect(find.text('Restart the messaging gateway?'), findsOneWidget);
    expect(find.textContaining('This gateway is shared'), findsOneWidget);
    // Two text buttons, Cancel first; nothing is filled.
    expect(find.byType(FilledButton), findsNothing);
    expect(
      tester.getTopLeft(find.text('Cancel')).dx,
      lessThan(tester.getTopLeft(find.text('Restart for all')).dx),
    );
    await tester.tap(find.text('Restart for all'));
    await tester.pump(const Duration(milliseconds: 600));
    await answered(tester);
    expect(server.requestsTo('POST', '/api/gateway/restart'), hasLength(1));
    // The child runs and the gateway is down: progress in the headline and
    // the row.
    server.on(
      'GET',
      '/api/status',
      gatewayStatus(
        running: false,
        state: 'starting',
        shared: ['default', 'work'],
      ),
    );
    await answered(tester);
    await tester.pump(const Duration(seconds: 2));
    await answered(tester);
    await shots.capture(tester, 'restarting');
    expect(find.text('Waiting for the gateway…'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 1200));
    await tester.pump(const Duration(milliseconds: 600));
    await shots.capture(tester, 'restarting-headline');
    expect(find.text('Restarting the messaging gateway…'), findsOneWidget);

    // It comes back.
    server
      ..on(
        'GET',
        '/api/actions/gateway-restart/status',
        action('gateway-restart', running: false),
      )
      ..on(
        'GET',
        '/api/status',
        gatewayStatus(running: true, shared: ['default', 'work']),
      );
    await until(tester, 'Running again');
    expect(find.text('Running again'), findsOneWidget);
    await shots.capture(tester, 'done');
    expect(find.text('Running again'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await letSocketsIdle(tester);
  });

  testWidgets('phone: start a gateway that is off, no question', (
    tester,
  ) async {
    final shots = ScreenshotRecorder('server-care-gateway-start');
    server
      ..on('POST', '/api/gateway/start', {
        'ok': true,
        'pid': 2,
        'name': 'gateway-start',
      })
      ..on(
        'GET',
        '/api/actions/gateway-start/status',
        action('gateway-start', running: true),
      );
    await pumpShell(
      tester,
      shots,
      size: const Size(390, 844),
      platform: TargetPlatform.android,
      brightness: Brightness.light,
    );
    await openServer(tester);
    await shots.capture(tester, 'off');
    await tester.tap(find.text('Start gateway').first);
    await tester.pump(const Duration(milliseconds: 600));
    await answered(tester);
    expect(find.text('Restart the messaging gateway?'), findsNothing);
    expect(server.requestsTo('POST', '/api/gateway/start'), hasLength(1));
    await tester.pump(const Duration(seconds: 2));
    await answered(tester);
    await shots.capture(tester, 'starting');
    expect(find.text('Starting the messaging gateway…'), findsOneWidget);

    server
      ..on(
        'GET',
        '/api/actions/gateway-start/status',
        action('gateway-start', running: false),
      )
      ..on('GET', '/api/status', gatewayStatus(running: true));
    await until(tester, 'Running again');
    expect(find.text('Running again'), findsOneWidget);
    await shots.capture(tester, 'done');
    await tester.pump(const Duration(seconds: 6));
    await letSocketsIdle(tester);
  });

  /// Scripts an update's server: [stage] says whether the child runs, the
  /// dashboard is down, or it is back on new code.
  void updateServer(String Function() stage) {
    DioException down(RequestOptions o) =>
        DioException.connectionError(requestOptions: o, reason: 'down');
    server
      ..on('POST', '/api/hermes/update', updateStarted())
      ..on('GET', '/api/hermes/update/receipt', receiptSuccess())
      ..onRequest('GET', '/api/health', (o) {
        final s = stage();
        if (s == 'down') throw down(o);
        return (
          status: 200,
          body: {
            'ok': true,
            'version': s == 'up' ? '0.23.0' : '0.22.2',
            'commit': s == 'up' ? 'new2222' : 'old1111',
            'auth_required': true,
          },
        );
      })
      ..onRequest('GET', '/api/actions/hermes-update/status', (o) {
        final s = stage();
        if (s == 'down') throw down(o);
        return (
          status: 200,
          body: {
            'name': 'hermes-update',
            'running': s == 'running',
            'exit_code': s == 'running' ? null : 0,
            'pid': 1,
            'lines': [
              '=== hermes-update started 2026-11-14 09:00:00 ===',
              'Fetching origin',
              'Installing dependencies',
            ],
          },
        );
      });
  }

  for (final (name, brightness) in [
    ('', Brightness.light),
    ('-dark', Brightness.dark),
  ]) {
    testWidgets('phone$name: update Hermes, leave and return, restart banner, '
        'success', (tester) async {
      final shots = ScreenshotRecorder('server-care-update$name');
      var stage = 'running';
      server.on('GET', '/api/status', {...statusHealthy(), 'active_agents': 2});
      updateServer(() => stage);
      await pumpShell(
        tester,
        shots,
        size: const Size(390, 844),
        platform: TargetPlatform.android,
        brightness: brightness,
      );
      await openServer(tester);
      await tester.tap(find.textContaining('Update available'));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'available');
      expect(find.text('Update Hermes'), findsOneWidget);

      await tester.tap(find.text('Update Hermes'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await shots.capture(tester, 'question');
      expect(find.text('Update Hermes now?'), findsOneWidget);
      expect(
        find.text('2 conversations on messaging channels will stop.'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        ),
        findsNothing,
      );
      expect(server.requestsTo('POST', '/api/hermes/update'), isEmpty);
      await tester.tap(find.text('Update').last);
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await tester.pump(const Duration(seconds: 2));
      await answered(tester);
      await shots.capture(tester, 'updating');
      expect(find.text('Downloading and installing'), findsOneWidget);
      expect(server.requestsTo('POST', '/api/hermes/update'), hasLength(1));

      // Leave for the chat while Hermes restarts: the banner follows.
      stage = 'down';
      await until(tester, 'Restarting Hermes');
      await back(tester);
      await back(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'banner-on-chat');
      const banner =
          "Hermes is restarting after the update. Chats continue when it's back.";
      expect(find.text(banner), findsOneWidget);

      // Back to the page through the banner: the current phase.
      await tester.tap(find.text(banner));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'restarting');
      expect(find.text('Restarting Hermes'), findsOneWidget);

      stage = 'up';
      await until(tester, 'Now running 0.23.0.');
      await shots.capture(tester, 'success');
      expect(find.text('Hermes is up to date'), findsOneWidget);
      await back(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'ready');
      expect(find.text('Hermes 0.23.0 is ready'), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
      await letSocketsIdle(tester);
    });
  }

  for (final (name, brightness) in [
    ('', Brightness.light),
    ('-dark', Brightness.dark),
  ]) {
    testWidgets('mac$name: the sidebar says Updating… and the banner shows', (
      tester,
    ) async {
      final shots = ScreenshotRecorder('server-care-update-mac$name');
      var stage = 'down';
      updateServer(() => stage);
      await pumpShell(
        tester,
        shots,
        size: const Size(1160, 760),
        platform: TargetPlatform.macOS,
        brightness: brightness,
      );
      final run = tester
          .element(find.byType(ChatScreen))
          .read<HermesUpdateRun>();
      run.start().ignore();
      await until(tester, 'Updating…');
      await shots.capture(tester, 'sidebar');
      expect(find.text('Updating…'), findsWidgets);
      expect(
        find.text(
          "Hermes is restarting after the update. Chats continue when it's back.",
        ),
        findsOneWidget,
      );
      stage = 'up';
      await until(tester, 'Hermes 0.23.0 is ready');
      await shots.capture(tester, 'ready');
      await tester.pump(const Duration(seconds: 7));
      await letSocketsIdle(tester);
    });
  }

  for (final (name, brightness) in [
    ('mac', Brightness.light),
    ('mac-dark', Brightness.dark),
  ]) {
    testWidgets('$name: sidebar row, status and usage', (tester) async {
      final shots = ScreenshotRecorder('server-care-$name');
      final gateway = allowanceGateway();
      await pumpShell(
        tester,
        shots,
        size: const Size(1160, 760),
        platform: TargetPlatform.macOS,
        brightness: brightness,
        gatewayConnect: gateway.connect,
      );
      await shots.capture(tester, 'sidebar');
      expect(find.text('Needs attention'), findsWidgets);

      await tester.tap(find.text('Server').first);
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'status');
      expect(find.text('The messaging gateway is off'), findsOneWidget);

      await openUsage(tester, shots);
      expect(find.text('Allowances · Hermes Max'), findsOneWidget);
      await back(tester);
      await logsAndCheck(tester, shots);
      await letSocketsIdle(tester);
    });
  }

  for (final (name, brightness) in [
    ('', Brightness.light),
    ('-dark', Brightness.dark),
  ]) {
    testWidgets('phone$name: the credits switch asks before it changes', (
      tester,
    ) async {
      final shots = ScreenshotRecorder('server-care-allowances$name');
      final gateway = allowanceGateway();
      await pumpShell(
        tester,
        shots,
        size: const Size(390, 844),
        platform: TargetPlatform.android,
        brightness: brightness,
        gatewayConnect: gateway.connect,
      );
      await openServer(tester);
      await openUsage(tester, shots);
      expect(find.text('76% used'), findsOneWidget);
      expect(find.text('100% used'), findsOneWidget);
      expect(find.text('Large models continue on credits'), findsOneWidget);

      await tester.tap(keepGoingSwitch());
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await shots.capture(tester, 'keep-going-question');
      expect(find.text('Keep going on credits?'), findsOneWidget);
      expect(gateway.methods, isNot(contains('billing.keep_going_on_credits')));
      // Two text buttons, Cancel first; nothing is filled.
      expect(
        tester.getTopLeft(find.text('Cancel')).dx,
        lessThan(tester.getTopLeft(find.text('Turn on')).dx),
      );
      await tester.tap(find.text('Turn on'));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'keep-going-on');
      expect(gateway.methods, contains('billing.keep_going_on_credits'));
      expect(tester.widget<Switch>(keepGoingSwitch()).value, isTrue);
      await back(tester);
      await back(tester);
      await letSocketsIdle(tester);
    });
  }

  // A window wide enough for the Server screen to show its list beside the
  // selected page: Windows and an iPad, light and dark. The Mac pushes its
  // pages at every width (see the `mac` tests above).
  for (final (name, platform, size, brightness) in [
    (
      'windows-wide',
      TargetPlatform.windows,
      const Size(1500, 800),
      Brightness.light,
    ),
    (
      'windows-wide-dark',
      TargetPlatform.windows,
      const Size(1500, 800),
      Brightness.dark,
    ),
    ('ipad-wide', TargetPlatform.iOS, const Size(1180, 820), Brightness.light),
    (
      'ipad-wide-dark',
      TargetPlatform.iOS,
      const Size(1180, 820),
      Brightness.dark,
    ),
  ]) {
    testWidgets('$name: the list beside Usage, Updates, Logs and the check', (
      tester,
    ) async {
      final shots = ScreenshotRecorder('server-care-$name');
      final gateway = allowanceGateway();
      await pumpShell(
        tester,
        shots,
        size: size,
        platform: platform,
        brightness: brightness,
        gatewayConnect: gateway.connect,
      );
      // Windows and an iPad show the Server entry in the account menu.
      await openServerFromAccount(tester);
      await shots.capture(tester, 'usage-default');
      expect(find.text('The messaging gateway is off'), findsOneWidget);
      expect(find.byType(UsagePage), findsOneWidget);
      expect(find.byType(ServerSplitView), findsOneWidget);
      // The wide metrics upper-case the section header.
      expect(find.text('76% used'), findsOneWidget);
      expect(find.text('This week'), findsOneWidget);

      await tapRow(tester, 'Updates');
      await shots.capture(tester, 'update');
      expect(find.byType(UpdatePage), findsOneWidget);

      await tapRow(tester, 'Logs');
      await shots.capture(tester, 'logs');
      expect(find.byType(ServerLogsPage), findsOneWidget);
      expect(find.byType(UpdatePage), findsNothing);

      await tapRow(tester, 'Run a check');
      await shots.capture(tester, 'check-before');
      expect(find.byType(ServerCheckPage), findsOneWidget);
      expect(find.text('Check Hermes for problems'), findsOneWidget);
      await tester.tap(find.text('Run check'));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'check-result');
      expect(find.text('1 problem and 1 warning'), findsWidgets);
      await letSocketsIdle(tester);
    });
  }

  // Logs: the lines, the tabs and filters, loading, no match, refused, offline
  // and the Copy question, on a phone and a Mac, in light and dark, and once
  // in German.
  for (final (name, platform, size, brightness, locale) in [
    (
      'phone',
      TargetPlatform.android,
      const Size(390, 844),
      Brightness.light,
      null,
    ),
    (
      'phone-dark',
      TargetPlatform.android,
      const Size(390, 844),
      Brightness.dark,
      null,
    ),
    (
      'phone-de',
      TargetPlatform.android,
      const Size(390, 844),
      Brightness.light,
      const Locale('de'),
    ),
    (
      'mac',
      TargetPlatform.macOS,
      const Size(1160, 760),
      Brightness.light,
      null,
    ),
    (
      'mac-dark',
      TargetPlatform.macOS,
      const Size(1160, 760),
      Brightness.dark,
      null,
    ),
  ]) {
    testWidgets('$name: logs, filters, states and the copy question', (
      tester,
    ) async {
      final german = locale != null;
      String t(String en, String de) => german ? de : en;
      final shots = ScreenshotRecorder('server-care-logs-$name');
      Completer<void>? hold = Completer<void>();
      var mode = 'lines';
      server.onRequest('GET', '/api/logs', (o) async {
        final gate = hold;
        if (gate != null) await gate.future;
        if (mode == 'offline') {
          throw DioException.connectionError(requestOptions: o, reason: 'down');
        }
        if (mode == 'refused') {
          return (
            status: 400,
            body: {'detail': 'The log file cannot be read by the dashboard.'},
          );
        }
        final search = o.queryParameters['search'];
        return (
          status: 200,
          body: {
            'lines': search == 'zzz'
                ? <String>[]
                : [
                    '2026-11-13 21:40:12,731 CRITICAL sessions.store: The session store could not be opened',
                    '2026-11-14 09:11:40,010 INFO gateway.run: Connected to 2 channels',
                    ...logsErrors,
                  ],
          },
        );
      });
      await pumpShell(
        tester,
        shots,
        size: size,
        platform: platform,
        brightness: brightness,
        locale: locale,
      );
      if (platform == TargetPlatform.macOS) {
        await tester.tap(find.text('Server').first);
        await tester.pump(const Duration(milliseconds: 600));
        await answered(tester);
      } else {
        await openServer(tester, accountTooltip: t('Account', 'Konto'));
      }
      await tester.scrollUntilVisible(
        find.text(t('Logs', 'Protokolle')),
        300,
        scrollable: find
            .ancestor(
              of: find.text(t('Messaging gateway', 'Messaging-Gateway')).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text(t('Logs', 'Protokolle')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(t('Logs', 'Protokolle')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await shots.capture(tester, 'loading');
      expect(
        find.bySemanticsLabel(t('Loading logs', 'Protokolle werden geladen')),
        findsWidgets,
      );

      hold.complete();
      hold = null;
      await answered(tester);
      await shots.capture(tester, 'lines');
      expect(find.text('Telegram failed'), findsOneWidget);

      await tester.tap(find.text('Agent'));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'agent');
      expect(
        server
            .requestsTo('GET', '/api/logs')
            .any((r) => r.queryParameters['file'] == 'agent'),
        isTrue,
      );

      await tester.enterText(find.byType(TextField).last, 'zzz');
      await tester.pump(const Duration(milliseconds: 500));
      await answered(tester);
      await shots.capture(tester, 'no-match');
      expect(
        find.text(t('No lines match', 'Keine passenden Zeilen')),
        findsOneWidget,
      );
      await tester.tap(find.text(t('Clear filters', 'Filter zurücksetzen')));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);

      mode = 'refused';
      await tester.tap(find.byKey(const Key('logs-refresh')));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'refused');
      expect(
        find.text('The log file cannot be read by the dashboard.'),
        findsOneWidget,
      );

      mode = 'offline';
      await tester.tap(find.text(t('Try again', 'Erneut versuchen')));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await shots.capture(tester, 'offline');
      expect(
        find.text(t("Can't reach Hermes", 'Hermes ist nicht erreichbar')),
        findsOneWidget,
      );

      mode = 'lines';
      await tester.tap(find.text(t('Try again', 'Erneut versuchen')));
      await tester.pump(const Duration(milliseconds: 600));
      await answered(tester);
      await tester.tap(find.byKey(const Key('logs-more')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(
        find.text(t('Copy shown lines', 'Angezeigte Zeilen kopieren')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await shots.capture(tester, 'copy-question');
      expect(
        find.text(
          t('Copy these log lines?', 'Diese Protokollzeilen kopieren?'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(t('Cancel', 'Abbrechen')));
      await tester.pump(const Duration(milliseconds: 600));
      await letSocketsIdle(tester);
    });
  }
}
