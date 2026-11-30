import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_otel/flutter_otel.dart' show BreadcrumbTrail;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/api/hermes_repositories.dart';
import 'package:hermes_app/src/chat/chat_transport.dart' show GatewayRequester;
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/server_care/server_care_controller.dart';
import 'package:hermes_app/src/server_care/server_care_repository.dart';
import 'package:hermes_app/src/server_care/usage_controller.dart';
import 'package:hermes_app/src/server_care/usage_page.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';
import 'package:hermes_app/src/widgets/loading_skeleton.dart';
import 'package:hermes_app/src/server_care/widgets/usage_chart.dart';
import 'package:hermes_app/src/server_care/widgets/usage_day_list.dart';
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../support/fake_gateway_requester.dart';
import '../support/fake_hermes_server.dart';
import 'server_care_fixtures.dart';
import '../support/test_localizations.dart';

void main() {
  late FakeHermesServer server;
  late BreadcrumbTrail trail;
  late ServerCareController care;
  late VoidCallback? runCheck;

  setUp(() {
    UsageController.resetRemembered();
    runCheck = null;
    trail = BreadcrumbTrail();
    server = FakeHermesServer()
      ..on('GET', '/api/status', statusHealthy())
      ..on('GET', '/api/analytics/usage', usage30(today: DateTime.now()));
    care = ServerCareController(
      repository: ServerCareRepository(server.client()),
      profile: 'default',
    );
  });

  tearDown(() => care.dispose());

  Future<void> pump(
    WidgetTester tester, {
    double width = 400,
    bool settle = true,
    bool readStatus = true,
    GatewayRequester? gateway,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    if (readStatus) await tester.runAsync(care.refresh);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<HermesRepositories>.value(
            value: HermesRepositories(server.client()),
          ),
          ChangeNotifierProvider<ServerCareController>.value(value: care),
          if (gateway != null)
            Provider<GatewayRequester?>.value(value: gateway),
          Provider<Breadcrumbs>.value(value: Breadcrumbs.of(trail)),
        ],
        child: MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildHermesLightTheme(platform: TargetPlatform.android),
          home: UsagePage(onRunCheck: runCheck),
        ),
      ),
    );
    // A loading skeleton pulses for as long as it is on screen.
    settle ? await tester.pumpAndSettle() : await tester.pump();
  }

  List<Map<String, dynamic>> reads() => server
      .requestsTo('GET', '/api/analytics/usage')
      .map((r) => r.queryParameters)
      .toList();

  testWidgets('shows totals, chart and models, and reads 30 days', (
    tester,
  ) async {
    await pump(tester);
    expect(reads(), [
      {'days': 30, 'profile': 'default'},
    ]);
    expect(find.text('Usage'), findsWidgets);
    expect(find.byType(UsageChart), findsOneWidget);
    expect(find.text('<model id>'), findsOneWidget);
    expect(find.textContaining('Days follow'), findsOneWidget);
  });

  testWidgets('window and metric switches send days and keep the profile', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('90 days'));
    await tester.pumpAndSettle();
    expect(reads().map((r) => r['days']), [30, 7, 90]);
    expect(reads().every((r) => r['profile'] == 'default'), isTrue);

    await tester.tap(find.text('Estimated cost'));
    await tester.pumpAndSettle();
    expect(reads(), hasLength(3));
    expect(
      tester.widget<UsageChart>(find.byType(UsageChart)).metric,
      UsageChartMetric.cost,
    );
  });

  testWidgets('the profile menu offers the server profiles', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('settings-subtitle-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'work'));
    await tester.pumpAndSettle();
    expect(reads().last, {'days': 30, 'profile': 'work'});
  });

  testWidgets('Show as table swaps the chart for the day list', (tester) async {
    await pump(tester);
    expect(find.byType(UsageDayList), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.byType(UsageChart), findsNothing);
    expect(find.byType(UsageDayList), findsOneWidget);
    expect(find.text('By day'), findsOneWidget);
  });

  testWidgets('side by side controls at desktop width', (tester) async {
    await pump(tester, width: 900);
    await tester.tap(find.text('90 days'));
    await tester.pumpAndSettle();
    expect(reads().last['days'], 90);
  });

  testWidgets('503 says usage cannot be read, with Run a check when given', (
    tester,
  ) async {
    server.on('GET', '/api/analytics/usage', {'detail': 'x'}, status: 503);
    await pump(tester);
    expect(find.text("Usage can't be read"), findsOneWidget);
    expect(find.text('Run a check'), findsNothing);
  });

  testWidgets('503 offers Run a check when the page has somewhere to go', (
    tester,
  ) async {
    var ran = 0;
    runCheck = () => ran++;
    server.on('GET', '/api/analytics/usage', {'detail': 'x'}, status: 503);
    await pump(tester);
    await tester.tap(find.text('Run a check'));
    expect(ran, 1);
  });

  testWidgets('empty window', (tester) async {
    server.on('GET', '/api/analytics/usage', {'daily': [], 'totals': {}});
    await pump(tester);
    expect(find.text('No usage in the last 30 days'), findsOneWidget);
    expect(
      find.text(
        'Usage appears here after Hermes answers a chat, a message or a '
        'scheduled task.',
      ),
      findsOneWidget,
    );
    expect(find.byType(UsageChart), findsNothing);
  });

  testWidgets('offline, then Try again', (tester) async {
    server.onRequest(
      'GET',
      '/api/analytics/usage',
      (_) => throw TimeoutException('x'),
    );
    await pump(tester);
    expect(find.text("Can't reach Hermes"), findsOneWidget);
    server.on('GET', '/api/analytics/usage', usage30(today: DateTime.now()));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text("Can't reach Hermes"), findsNothing);
    expect(find.byType(UsageChart), findsOneWidget);
  });

  testWidgets("a refused read shows Hermes' text", (tester) async {
    server.on('GET', '/api/analytics/usage', {
      'detail': 'Not now',
    }, status: 400);
    await pump(tester);
    expect(find.text('Not now'), findsOneWidget);
  });

  testWidgets('a late answer for a replaced window is dropped', (tester) async {
    final slow = Completer<void>();
    var calls = 0;
    server.onRequest('GET', '/api/analytics/usage', (request) async {
      // The first read (30 days) is answered after the switch to 7.
      if (calls++ == 0) await slow.future;
      return (
        status: 200,
        body: request.queryParameters['days'] == 7
            ? usage30(today: DateTime.now())
            : {'daily': [], 'totals': {}},
      );
    });
    await pump(tester, settle: false);
    expect(find.byType(LoadingSkeleton), findsOneWidget);
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(find.byType(UsageChart), findsOneWidget);
    slow.complete();
    await tester.pumpAndSettle();
    expect(find.byType(UsageChart), findsOneWidget);
    expect(find.textContaining('No usage'), findsNothing);
  });

  testWidgets('the breadcrumb carries only the window', (tester) async {
    await pump(tester);
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    final crumbs = trail.recent.toList();
    expect(crumbs.single.name, 'server_care.usage.opened');
    expect(crumbs.single.attributes, {'days': 30});
    final all = [for (final c in crumbs) '${c.name} ${c.attributes}'].join();
    for (final secret in ['default', 'work', '<model id>', '876', '1.2']) {
      expect(all, isNot(contains(secret)));
    }
  });

  testWidgets('the chart starts on the newest day that has use', (
    tester,
  ) async {
    await pump(tester);
    // The newest day with tokens in the fixture is 2 days back; today is empty.
    final newest = DateFormat(
      'd MMM',
      'en',
    ).format(DateTime.now().subtract(const Duration(days: 2)));
    expect(find.textContaining('$newest · '), findsOneWidget);
    expect(find.textContaining('0 tokens · 0 conversations'), findsNothing);
  });

  testWidgets('a failed refresh keeps the report and says so', (tester) async {
    await pump(tester);
    expect(find.text("Couldn't refresh usage"), findsNothing);
    server.on('GET', '/api/analytics/usage', {}, status: 500);
    await tester.tap(find.byKey(const Key('usage-refresh')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text("Couldn't refresh usage"), findsOneWidget);
    expect(find.byType(UsageChart), findsOneWidget);
  });

  testWidgets('with no profile and no way to learn one it ends with a retry', (
    tester,
  ) async {
    care.dispose();
    care = ServerCareController(
      repository: ServerCareRepository(server.client()),
    );
    var lookups = 0;
    final answer = Completer<void>();
    care.lookUpProfile = () async {
      lookups++;
      if (lookups == 1) await answer.future;
      care.profileLookupEnded(found: false);
    };
    final first = care.refresh();
    await pump(tester, settle: false, readStatus: false);
    // A skeleton while the lookup is still going.
    expect(find.byType(LoadingSkeleton), findsOneWidget);
    answer.complete();
    await first;
    await tester.pump();
    await tester.pump();
    expect(find.text("Can't reach Hermes"), findsOneWidget);
    // Only a tap tries again.
    expect(lookups, 1);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(lookups, 2);
  });

  /// A `billing.state` answer for a window plan, with reset instants ahead of
  /// the clock the page reads them with.
  Map<String, Object?> allowanceState({Object? keepGoing = false}) {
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
            'left_fraction': 1.0,
            'style': 'green',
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

  Finder keepGoingSwitch() => find.descendant(
    of: find.byKey(const Key('usage-allowances-keep-going')),
    matching: find.byType(Switch),
  );

  testWidgets('a window plan shows one bar per allowance beside the chart', (
    tester,
  ) async {
    final gateway = FakeGatewayRequester((_, _) => allowanceState());
    await pump(tester, gateway: gateway);
    expect(gateway.callsTo('billing.state').single.$2, {'profile': 'default'});
    expect(find.text('Allowances · Hermes Max'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('Large models'), findsOneWidget);
    expect(find.text('76% used'), findsOneWidget);
    expect(find.text('45% used'), findsOneWidget);
    expect(find.text('0% used'), findsOneWidget);
    // The reset time is measured from now, not read off the server's word.
    expect(find.text('Resets in 5h'), findsOneWidget);
    expect(find.text('Resets in 2d 3h'), findsOneWidget);
    expect(find.text('Resets in 12d'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
    // The chart is still the page's own.
    expect(find.byType(UsageChart), findsOneWidget);
  });

  testWidgets('an exhausted large-model allowance says what happens next', (
    tester,
  ) async {
    final state = allowanceState();
    final plan = state['plan_usage']! as Map<String, Object?>;
    plan['credits_pay'] = false;
    (plan['gauges']! as List).last as Map<String, Object?>
      ..['left_fraction'] = 0.0
      ..['style'] = 'red';
    final gateway = FakeGatewayRequester((_, _) => state);
    await pump(tester, gateway: gateway);
    expect(find.text('Large models paused until it resets'), findsOneWidget);
  });

  testWidgets('a credits plan and no gateway draw no allowance section', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('Allowances'), findsNothing);

    final credits = FakeGatewayRequester(
      (_, _) => {
        'ok': true,
        'logged_in': true,
        'keep_going_on_credits': null,
        'plan_usage': null,
      },
    );
    await pump(tester, gateway: credits);
    expect(find.textContaining('Allowances'), findsNothing);
    expect(find.byType(UsageChart), findsOneWidget);
  });

  testWidgets('the switch asks, and sends one change only when confirmed', (
    tester,
  ) async {
    var on = false;
    final gateway = FakeGatewayRequester((method, _) {
      if (method == 'billing.state') return allowanceState(keepGoing: on);
      on = true;
      return {'ok': true};
    });
    await pump(tester, gateway: gateway);
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isFalse);

    await tester.tap(keepGoingSwitch());
    await tester.pumpAndSettle();
    expect(find.text('Keep going on credits?'), findsOneWidget);
    expect(find.textContaining('keep working on your credits'), findsWidgets);
    expect(gateway.callsTo('billing.keep_going_on_credits'), isEmpty);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(gateway.callsTo('billing.keep_going_on_credits'), isEmpty);
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isFalse);

    await tester.tap(keepGoingSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(gateway.callsTo('billing.keep_going_on_credits').single.$2, {
      'profile': 'default',
      'enabled': true,
    });
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isTrue);
  });

  testWidgets('a refused change stays off and says why', (tester) async {
    final gateway = FakeGatewayRequester(
      (method, _) => method == 'billing.state'
          ? allowanceState()
          : {'ok': false, 'error': 'insufficient_scope'},
    );
    await pump(tester, gateway: gateway);
    await tester.tap(keepGoingSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isFalse);
    expect(find.textContaining('needs billing approval'), findsOneWidget);
  });

  testWidgets("Refresh lets a person's read correct an acknowledged switch", (
    tester,
  ) async {
    // The server's snapshot keeps the old position after the write.
    final gateway = FakeGatewayRequester(
      (method, _) =>
          method == 'billing.state' ? allowanceState() : {'ok': true},
    );
    await pump(tester, gateway: gateway);
    await tester.tap(keepGoingSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isTrue);

    await tester.tap(find.byKey(const Key('usage-refresh')));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isFalse);
  });

  testWidgets("the row's Try again also corrects an acknowledged switch", (
    tester,
  ) async {
    var readsFail = false;
    final gateway = FakeGatewayRequester((method, _) {
      if (method == 'billing.state') {
        if (readsFail) throw const GatewayConnectionClosed();
        return allowanceState();
      }
      // The read after the acknowledgement fails, so the row offers Try again.
      readsFail = true;
      return {'ok': true};
    });
    await pump(tester, gateway: gateway);
    await tester.tap(keepGoingSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.text("Allowances can't be loaded"), findsOneWidget);

    readsFail = false;
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('usage-allowances')),
        matching: find.text('Try again'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isFalse);
  });

  testWidgets('a failed allowance read leaves the chart and offers Try again', (
    tester,
  ) async {
    final gateway = FakeGatewayRequester((_, _) => throw TimeoutException('x'));
    await pump(tester, gateway: gateway);
    expect(find.text("Allowances can't be loaded"), findsOneWidget);
    expect(find.text("Can't reach Hermes"), findsOneWidget);
    expect(find.byType(UsageChart), findsOneWidget);

    gateway.answer = (_, _) => allowanceState();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('usage-allowances')),
        matching: find.text('Try again'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets("a refused read shows Hermes' own text", (tester) async {
    var refusal = {'ok': false, 'error': 'could not load billing state'};
    final gateway = FakeGatewayRequester(
      (_, _) => refusal.isEmpty
          ? throw const GatewayRpcException(4000, 'Not now')
          : refusal,
    );
    await pump(tester, gateway: gateway);
    expect(find.text('could not load billing state'), findsOneWidget);

    // A JSON-RPC message is the server's words too.
    refusal = {};
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('usage-allowances')),
        matching: find.text('Try again'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not now'), findsOneWidget);
  });

  testWidgets('a chat profile change follows on the allowances', (
    tester,
  ) async {
    final gateway = FakeGatewayRequester(
      (method, _) =>
          method == 'billing.state' ? allowanceState() : {'ok': true},
    );
    await pump(tester, gateway: gateway);
    await tester.tap(keepGoingSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isTrue);

    care.profileChanged('work');
    await tester.pumpAndSettle();
    expect(gateway.callsTo('billing.state').last.$2, {'profile': 'work'});
    expect(reads().last, {'days': 30, 'profile': 'work'});
    expect(tester.widget<Switch>(keepGoingSwitch()).value, isFalse);
  });

  testWidgets('a pull reads the chart and the allowances', (tester) async {
    final gateway = FakeGatewayRequester((_, _) => allowanceState());
    await pump(tester, gateway: gateway);
    expect(gateway.callsTo('billing.state'), hasLength(1));

    await tester.fling(
      find.byType(GroupedListView),
      const Offset(0, 400),
      1000,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(gateway.callsTo('billing.state'), hasLength(2));
  });

  testWidgets("the page's Try again reads the allowances too", (tester) async {
    server.onRequest(
      'GET',
      '/api/analytics/usage',
      (_) => throw TimeoutException('x'),
    );
    final gateway = FakeGatewayRequester((_, _) => allowanceState());
    await pump(tester, gateway: gateway);
    expect(find.text("Can't reach Hermes"), findsOneWidget);
    final before = gateway.callsTo('billing.state').length;

    server.on('GET', '/api/analytics/usage', usage30(today: DateTime.now()));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(gateway.callsTo('billing.state'), hasLength(before + 1));
  });

  testWidgets('the allowances follow the page profile', (tester) async {
    final gateway = FakeGatewayRequester((_, _) => allowanceState());
    await pump(tester, gateway: gateway);
    await tester.tap(find.byKey(const Key('settings-subtitle-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'work'));
    await tester.pumpAndSettle();
    expect(gateway.callsTo('billing.state').last.$2, {'profile': 'work'});
  });

  testWidgets('Refresh reads the allowances again', (tester) async {
    final gateway = FakeGatewayRequester((_, _) => allowanceState());
    await pump(tester, gateway: gateway);
    expect(gateway.callsTo('billing.state'), hasLength(1));
    await tester.tap(find.byKey(const Key('usage-refresh')));
    await tester.pumpAndSettle();
    expect(gateway.callsTo('billing.state'), hasLength(2));
  });
}
