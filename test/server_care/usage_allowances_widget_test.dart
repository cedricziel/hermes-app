import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/server_care/usage_allowances.dart';
import 'package:hermes_app/src/server_care/widgets/usage_allowances.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';

import '../support/test_localizations.dart';

/// The allowance rows' own states: what a gauge without figures says, what a
/// missing or passed reset instant says, how each pause reads, and the unit
/// forms each locale uses.
void main() {
  final now = DateTime.utc(2026, 11, 29, 12);

  UsageAllowance gauge({
    String label = 'day',
    double? left,
    Duration? refillsIn,
    String scope = 'all',
    String? title,
  }) => UsageAllowance(
    label: label,
    title: title,
    leftFraction: left,
    resetsAt: refillsIn == null ? null : now.add(refillsIn),
    scope: scope,
    style: UsageAllowanceStyle.ok,
  );

  UsageAllowances plan({
    required List<UsageAllowance> allowances,
    String? paused,
    bool? creditsPay,
    bool? keepGoing,
  }) => UsageAllowances(
    plan: 'Hermes Max',
    allowances: allowances,
    pausedReason: paused,
    creditsPay: creditsPay,
    keepGoingOnCredits: keepGoing,
  );

  Future<void> pump(
    WidgetTester tester,
    UsageAllowances plan, {
    Locale? locale,
    UsageAllowanceToggleOutcome? keepGoingFailure,
  }) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        theme: buildHermesLightTheme(platform: TargetPlatform.android),
        home: Scaffold(
          body: GroupedListView(
            children: [
              UsageAllowancesSection(
                plan: plan,
                keepGoingFailure: keepGoingFailure,
                now: now,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a gauge without a figure says so, and draws no bar', (
    tester,
  ) async {
    await pump(
      tester,
      plan(
        allowances: [
          gauge(left: null, refillsIn: const Duration(hours: 5, minutes: 1)),
        ],
      ),
    );
    expect(find.text('Not reported'), findsOneWidget);
    expect(find.textContaining('0% used'), findsNothing);
    expect(find.textContaining('% used'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    // The reset time it does know is still said.
    expect(find.text('Resets in 5h'), findsOneWidget);
  });

  testWidgets('a gauge without a reset instant never says "soon"', (
    tester,
  ) async {
    await pump(tester, plan(allowances: [gauge(left: 0.5)]));
    expect(find.text('50% used'), findsOneWidget);
    expect(find.text('Reset time not reported'), findsOneWidget);
    expect(find.text('Resets soon'), findsNothing);
  });

  testWidgets('a reset instant behind the clock says it passed, not soon', (
    tester,
  ) async {
    await pump(
      tester,
      plan(
        allowances: [gauge(left: 0.5, refillsIn: const Duration(hours: -2))],
      ),
    );
    expect(find.text('Reset time passed'), findsOneWidget);
    expect(find.text('Resets soon'), findsNothing);
  });

  testWidgets('an instant under a minute away says soon', (tester) async {
    await pump(
      tester,
      plan(
        allowances: [gauge(left: 0.5, refillsIn: const Duration(seconds: 30))],
      ),
    );
    expect(find.text('Resets soon'), findsOneWidget);
    expect(find.text('Reset time passed'), findsNothing);
  });

  for (final (reason, sentence) in [
    (
      'payment_past_due',
      "Included usage is paused: the plan's payment is past due",
    ),
    ('admin_paused', 'Included usage is paused'),
  ]) {
    testWidgets('a paused plan names the pause: $reason', (tester) async {
      await pump(
        tester,
        plan(
          paused: reason,
          allowances: [gauge(left: 0.5, refillsIn: const Duration(hours: 5))],
        ),
      );
      expect(find.text(sentence), findsOneWidget);
      expect(find.textContaining('Resets in'), findsNothing);
    });
  }

  testWidgets('the reset time uses the locale unit forms', (tester) async {
    await pump(
      tester,
      plan(
        allowances: [
          gauge(
            label: 'day',
            left: 0.5,
            refillsIn: const Duration(minutes: 12),
          ),
          gauge(
            label: 'week',
            left: 0.5,
            refillsIn: const Duration(hours: 5, minutes: 1),
          ),
          gauge(
            label: 'month',
            left: 0.5,
            refillsIn: const Duration(days: 2, hours: 3, minutes: 1),
          ),
          gauge(
            label: 'top_tier',
            left: 1,
            refillsIn: const Duration(days: 3, minutes: 1),
          ),
        ],
      ),
    );
    expect(find.text('Resets in 12m'), findsOneWidget);
    expect(find.text('Resets in 5h'), findsOneWidget);
    expect(find.text('Resets in 2d 3h'), findsOneWidget);
    expect(find.text('Resets in 3d'), findsOneWidget);

    await pump(
      tester,
      plan(
        allowances: [
          gauge(
            label: 'day',
            left: 0.5,
            refillsIn: const Duration(minutes: 12),
          ),
          gauge(
            label: 'week',
            left: 0.5,
            refillsIn: const Duration(hours: 5, minutes: 1),
          ),
          gauge(
            label: 'month',
            left: 0.5,
            refillsIn: const Duration(days: 2, hours: 3, minutes: 1),
          ),
          gauge(
            label: 'top_tier',
            left: 1,
            refillsIn: const Duration(days: 3, minutes: 1),
          ),
        ],
      ),
      locale: const Locale('de'),
    );
    expect(find.text('Zurücksetzung in 12 Min.'), findsOneWidget);
    expect(find.text('Zurücksetzung in 5 Std.'), findsOneWidget);
    expect(find.text('Zurücksetzung in 2 Tg. 3 Std.'), findsOneWidget);
    expect(find.text('Zurücksetzung in 3 Tg.'), findsOneWidget);
  });

  testWidgets(
    'an exhausted large-model row follows credits_pay, or says it is unknown',
    (tester) async {
      UsageAllowances withCredits(bool? creditsPay) => plan(
        creditsPay: creditsPay,
        allowances: [
          gauge(
            label: 'top_tier',
            left: 0,
            scope: 'top_tier',
            refillsIn: const Duration(days: 3),
          ),
        ],
      );

      await pump(tester, withCredits(true));
      expect(find.text('Large models continue on credits'), findsOneWidget);

      await pump(tester, withCredits(false));
      expect(find.text('Large models paused until it resets'), findsOneWidget);

      await pump(tester, withCredits(null));
      expect(
        find.text(
          "Large models: Hermes didn't say whether they continue on credits.",
        ),
        findsOneWidget,
      );
      expect(find.text('Large models paused until it resets'), findsNothing);
    },
  );

  testWidgets('a lost change never says the setting did not change', (
    tester,
  ) async {
    const unconfirmed =
        "Hermes didn't answer. The setting may have changed; Refresh to check.";
    for (final outcome in [
      UsageAllowanceToggleOutcome.offline,
      UsageAllowanceToggleOutcome.unreadable,
    ]) {
      await pump(
        tester,
        plan(
          keepGoing: false,
          allowances: [
            gauge(left: 0.5, refillsIn: const Duration(hours: 5, minutes: 1)),
          ],
        ),
        keepGoingFailure: outcome,
      );
      expect(find.text(unconfirmed), findsOneWidget, reason: '$outcome');
      expect(find.textContaining("Couldn't change it"), findsNothing);
    }
  });

  testWidgets("a server without the method says it can't change the setting", (
    tester,
  ) async {
    await pump(
      tester,
      plan(
        keepGoing: false,
        allowances: [
          gauge(left: 0.5, refillsIn: const Duration(hours: 5, minutes: 1)),
        ],
      ),
      keepGoingFailure: UsageAllowanceToggleOutcome.unsupported,
    );
    expect(find.text("This server can't change the setting."), findsOneWidget);
    expect(find.textContaining("Couldn't change it"), findsNothing);
  });

  testWidgets('a refused change says it did not happen', (tester) async {
    await pump(
      tester,
      plan(
        keepGoing: false,
        allowances: [
          gauge(left: 0.5, refillsIn: const Duration(hours: 5, minutes: 1)),
        ],
      ),
      keepGoingFailure: UsageAllowanceToggleOutcome.refused,
    );
    expect(find.textContaining("Couldn't change it"), findsOneWidget);
    expect(find.textContaining('may have changed'), findsNothing);
  });

  test('the failure detail is Hermes words or the generic line', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(allowanceFailureDetail(l10n, 'Not now'), 'Not now');
    expect(allowanceFailureDetail(l10n, 'Server error'), 'Server error');
    expect(
      allowanceFailureDetail(l10n, null),
      l10n.serverCareUsageAllowancesFailedDetail,
    );
    expect(
      allowanceFailureDetail(l10n, '  '),
      l10n.serverCareUsageAllowancesFailedDetail,
    );
  });

  testWidgets('the screen reader label never says "Not reported used"', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      plan(
        allowances: [
          gauge(left: null, refillsIn: const Duration(hours: 5, minutes: 1)),
        ],
      ),
    );
    expect(
      find.bySemanticsLabel('Today. Not reported. Resets in 5h'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Not reported used')), findsNothing);
    semantics.dispose();
  });
}
