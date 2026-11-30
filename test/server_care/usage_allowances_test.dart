import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/server_care/usage_allowances.dart';
import 'package:hermes_app/src/server_care/widgets/usage_format.dart';
import 'package:intl/intl.dart';

/// A `billing.state` result for a usage-window plan, as the gateway sends it
/// (tui_gateway/billing_view.py at Hermes a428f53), with the parts the app does
/// not read left out.
Map<String, Object?> windowPlan({
  Object? planUsage,
  Object? keepGoing,
  Object? ok,
  Object? error,
}) => {
  'ok': ?ok,
  'logged_in': true,
  'org_name': 'Personal',
  'role': 'owner',
  'is_admin': true,
  'balance_usd': '4.2',
  'balance_display': r'$4.20',
  'keep_going_on_credits': ?keepGoing,
  'error': ?error,
  'plan_usage':
      planUsage ??
      {
        'kind': 'usage_window',
        'plan': 'Hermes Max',
        'gauges': [
          {
            'label': 'day',
            'left_fraction': 0.24,
            'style': 'red',
            'resets_at_ms': 1795000000000,
            'scope': 'all',
            'title': '',
          },
          {
            'label': 'week',
            'left_fraction': 0.55,
            'style': 'yellow',
            'resets_at_ms': 1795500000000,
            'scope': 'all',
            'title': '',
          },
          {
            'label': 'top_tier',
            'left_fraction': 1.0,
            'style': 'green',
            'resets_at_ms': 1796000000000,
            'scope': 'top_tier',
            'title': 'Monthly large-model',
          },
        ],
        'top_tier_model_ids': ['some-large-model'],
        'subscription_model_ids': <String>[],
        'featured_model_ids': <String>[],
        'paused_reason': null,
        'credits_pay': true,
      },
  'usage': {'ok': true, 'available': false},
};

void main() {
  group('UsageAllowances.parse', () {
    test('reads a window plan with one allowance per gauge, in order', () {
      final plan = UsageAllowances.parse(windowPlan(keepGoing: false));
      expect(plan, isNotNull);
      expect(plan!.plan, 'Hermes Max');
      expect(plan.allowances.map((a) => a.label), ['day', 'week', 'top_tier']);
      expect(plan.allowances.first.leftFraction, 0.24);
      expect(plan.allowances.first.style, UsageAllowanceStyle.danger);
      expect(plan.allowances[1].style, UsageAllowanceStyle.warning);
      expect(plan.allowances[2].style, UsageAllowanceStyle.ok);
      expect(plan.allowances[2].topTierOnly, isTrue);
      expect(plan.allowances.first.topTierOnly, isFalse);
      expect(plan.pausedReason, isNull);
      expect(plan.isPaused, isFalse);
      expect(plan.creditsPay, isTrue);
      expect(plan.keepGoingOnCredits, isFalse);
    });

    test('a credits plan has no allowances to show', () {
      expect(
        UsageAllowances.parse({
          'ok': true,
          'logged_in': true,
          'keep_going_on_credits': null,
          'plan_usage': null,
          'usage': {'ok': true, 'available': true},
        }),
        isNull,
      );
      expect(
        UsageAllowances.parse(
          windowPlan(
            planUsage: {
              'kind': 'credit_grant',
              'plan': 'Credits',
              'gauges': [],
            },
          ),
        ),
        isNull,
      );
    });

    test('a server that is not logged in reports no plan', () {
      expect(
        UsageAllowances.parse({
          'ok': true,
          'logged_in': false,
          'plan_usage': null,
        }),
        isNull,
      );
    });

    test('an empty gauge list is a plan without allowances, not no plan', () {
      final plan = UsageAllowances.parse(
        windowPlan(
          planUsage: {
            'kind': 'usage_window',
            'plan': 'Hermes Max',
            'gauges': <Object?>[],
            'paused_reason': null,
            'credits_pay': null,
          },
        ),
      );
      expect(plan, isNotNull);
      expect(plan!.allowances, isEmpty);
      expect(plan.creditsPay, isNull);
    });

    test('a gauge without figures keeps them unknown, never zero', () {
      final plan = UsageAllowances.parse(
        windowPlan(
          planUsage: {
            'kind': 'usage_window',
            'plan': 'Hermes Max',
            'gauges': [
              {'label': 'burst', 'style': 'green', 'title': 'Burst minutes'},
            ],
          },
        ),
      );
      final gauge = plan!.allowances.single;
      expect(gauge.label, 'burst');
      expect(gauge.title, 'Burst minutes');
      expect(gauge.leftFraction, isNull);
      expect(gauge.usedFraction, isNull);
      expect(gauge.resetsAt, isNull);
      expect(gauge.style, UsageAllowanceStyle.ok);
    });

    test('skips a gauge with no label and keeps the rest', () {
      final plan = UsageAllowances.parse(
        windowPlan(
          planUsage: {
            'kind': 'usage_window',
            'plan': null,
            'gauges': [
              {'left_fraction': 0.5, 'style': 'green'},
              {'label': 'day', 'left_fraction': 0.5, 'style': 'green'},
            ],
          },
        ),
      );
      expect(plan!.allowances.single.label, 'day');
      expect(plan.plan, isNull);
    });

    test('an unknown style is unknown, not healthy', () {
      final plan = UsageAllowances.parse(
        windowPlan(
          planUsage: {
            'kind': 'usage_window',
            'gauges': [
              {'label': 'day', 'left_fraction': 0.5, 'style': 'chartreuse'},
            ],
          },
        ),
      );
      expect(plan!.allowances.single.style, UsageAllowanceStyle.unknown);
    });

    test('rows of the wrong type are skipped, not fatal', () {
      final plan = UsageAllowances.parse(
        windowPlan(
          planUsage: {
            'kind': 'usage_window',
            'plan': 7,
            'gauges': [
              'day',
              null,
              {'label': 3, 'left_fraction': 'half'},
              {'label': 'day', 'left_fraction': 0.5, 'style': 'green'},
            ],
            'paused_reason': 4,
            'credits_pay': 'yes',
          },
          keepGoing: 'on',
        ),
      );
      expect(plan, isNotNull);
      expect(plan!.plan, isNull);
      expect(plan.allowances.single.label, 'day');
      expect(plan.allowances.single.leftFraction, 0.5);
      expect(plan.pausedReason, isNull);
      expect(plan.creditsPay, isNull);
      expect(plan.keepGoingOnCredits, isNull);
    });

    test('a reset instant is read from epoch milliseconds, in UTC', () {
      final plan = UsageAllowances.parse(windowPlan());
      expect(
        plan!.allowances.first.resetsAt,
        DateTime.fromMillisecondsSinceEpoch(1795000000000, isUtc: true),
      );
    });

    test('a value that is not an object is no plan', () {
      expect(UsageAllowances.parse(null), isNull);
      expect(UsageAllowances.parse('ok'), isNull);
      expect(UsageAllowances.parse([windowPlan()]), isNull);
    });

    test('used is the rest of what is left, clamped', () {
      const cases = [
        (1.0, 0.0),
        (0.24, 0.76),
        (0.0, 1.0),
        (1.4, 0.0),
        (-0.2, 1.0),
      ];
      for (final (left, used) in cases) {
        final gauge = UsageAllowance(label: 'day', leftFraction: left);
        expect(gauge.usedFraction, closeTo(used, 1e-9), reason: '$left');
      }
    });

    test('a spent allowance is exhausted, an unknown one is not', () {
      expect(
        const UsageAllowance(label: 'day', leftFraction: 0).isExhausted,
        isTrue,
      );
      expect(
        const UsageAllowance(label: 'day', leftFraction: 0.01).isExhausted,
        isFalse,
      );
      expect(const UsageAllowance(label: 'day').isExhausted, isFalse);
    });

    test('a spent copy keeps the rest of the plan', () {
      final plan = UsageAllowances.parse(windowPlan(keepGoing: true))!;
      final flipped = plan.withKeepGoingOnCredits(false);
      expect(flipped.keepGoingOnCredits, isFalse);
      expect(flipped.plan, 'Hermes Max');
      expect(flipped.allowances, same(plan.allowances));
      expect(flipped.creditsPay, isTrue);
      expect(plan.keepGoingOnCredits, isTrue);
      // A change of the setting forgets what credits do until a read says.
      final unknown = plan.withKeepGoingOnCredits(true, creditsUnknown: true);
      expect(unknown.keepGoingOnCredits, isTrue);
      expect(unknown.creditsPay, isNull);
    });
  });

  group('percent used', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    test('is a whole percent, floored', () {
      expect(formatUsedPercent(l10n, 0.624), '62%');
      expect(formatUsedPercent(l10n, 0.6299), '62%');
      expect(formatUsedPercent(l10n, 1), '100%');
    });

    test('is <1% for a sliver and 0% only for nothing', () {
      expect(formatUsedPercent(l10n, 0), '0%');
      expect(formatUsedPercent(l10n, 0.0005), '<1%');
      expect(formatUsedPercent(l10n, -0.2), '0%');
      expect(formatUsedPercent(l10n, 3), '100%');
    });

    test('follows the locale', () {
      final de = lookupAppLocalizations(const Locale('de'));
      expect(
        formatUsedPercent(de, 0.42),
        NumberFormat.percentPattern('de').format(0.42),
      );
    });
  });

  group('reset time', () {
    final now = DateTime.utc(2026, 11, 29, 12);
    final en = lookupAppLocalizations(const Locale('en'));
    final de = lookupAppLocalizations(const Locale('de'));

    test('is a compact duration until the reset', () {
      String at(Duration d) =>
          formatAllowanceResetDuration(en, now.add(d), now: now);
      expect(at(const Duration(minutes: 12)), '12m');
      expect(at(const Duration(hours: 5)), '5h');
      expect(at(const Duration(hours: 21)), '21h');
      expect(at(const Duration(days: 2, hours: 3)), '2d 3h');
      expect(at(const Duration(days: 3)), '3d');
    });

    test('uses the locale unit forms', () {
      String at(Duration d) =>
          formatAllowanceResetDuration(de, now.add(d), now: now);
      expect(at(const Duration(minutes: 12)), '12 Min.');
      expect(at(const Duration(hours: 5)), '5 Std.');
      expect(at(const Duration(days: 2, hours: 3)), '2 Tg. 3 Std.');
      expect(at(const Duration(days: 3)), '3 Tg.');
    });

    test('is empty under a minute away and when the instant is missing', () {
      expect(
        formatAllowanceResetDuration(
          en,
          now.add(const Duration(seconds: 30)),
          now: now,
        ),
        '',
      );
      expect(formatAllowanceResetDuration(en, null, now: now), '');
    });

    test('a passed instant is passed, not soon', () {
      expect(
        allowanceResetPassed(now.subtract(const Duration(hours: 1)), now: now),
        isTrue,
      );
      expect(allowanceResetPassed(now, now: now), isTrue);
      expect(
        allowanceResetPassed(now.add(const Duration(seconds: 1)), now: now),
        isFalse,
      );
      expect(allowanceResetPassed(null, now: now), isFalse);
    });
  });
}
