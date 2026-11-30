import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/server_care/care_result.dart';
import 'package:hermes_app/src/server_care/usage_allowances.dart';
import 'package:hermes_app/src/server_care/usage_allowances_controller.dart';
import 'package:hermes_app/src/server_care/usage_allowances_repository.dart';
import 'package:hermes_app/src/telemetry/telemetry.dart';

import '../support/recording_tracer.dart';

/// A gateway the test drives: every call is recorded, and an answer can wait
/// for the test to let it go.
class FakeGateway {
  final calls = <(String, Map<String, Object?>)>[];

  /// What `billing.state` answers, or a function of the call.
  Object? Function(String profile)? state;

  /// What `billing.keep_going_on_credits` answers.
  Object? Function(String profile, bool enabled)? toggle;

  /// Holds an answer until the test lets it go, by method.
  final holds = <String, Completer<void>>{};

  /// The position the last accepted write set, for a `state` that follows it.
  bool? lastToggled;

  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  }) async {
    calls.add((method, params));
    final held = holds[method];
    if (held != null) await held.future;
    final answer = method == 'billing.state'
        ? state?.call(params['profile'] as String? ?? '')
        : toggle?.call(
            params['profile'] as String? ?? '',
            params['enabled'] as bool? ?? false,
          );
    if (answer is Exception) throw answer;
    final map = answer as Map<String, Object?>? ?? const {};
    if (method == 'billing.keep_going_on_credits' && map['ok'] == true) {
      lastToggled = params['enabled'] as bool?;
    }
    return map;
  }
}

Map<String, Object?> windowState({
  Object? keepGoing = false,
  Object? gauges,
  Object? paused,
  Object? creditsPay = true,
}) => {
  'ok': true,
  'logged_in': true,
  'keep_going_on_credits': keepGoing,
  'plan_usage': {
    'kind': 'usage_window',
    'plan': 'Hermes Max',
    'gauges':
        gauges ??
        [
          {
            'label': 'day',
            'left_fraction': 0.5,
            'style': 'yellow',
            'resets_at_ms': 1795000000000,
            'scope': 'all',
            'title': '',
          },
        ],
    'paused_reason': paused,
    'credits_pay': creditsPay,
  },
};

void main() {
  late FakeGateway gateway;
  late RecordingTracer tracer;

  ConnectionTelemetry telemetry() => ConnectionTelemetry(
    tracer: tracer,
    serverAttributes: const {'hermes.version': '0.23.0'},
  );

  UsageAllowancesController build(String? profile) => UsageAllowancesController(
    repository: UsageAllowancesRepository(gateway.call),
    profile: profile,
    telemetry: telemetry(),
  );

  setUp(() {
    gateway = FakeGateway();
    tracer = RecordingTracer();
  });

  test('no profile, no read', () async {
    final controller = build(null);
    await controller.load();
    expect(gateway.calls, isEmpty);
    expect(controller.shown, isFalse);
    controller.dispose();
  });

  test('a window plan is shown with its allowances', () async {
    gateway.state = (_) => windowState();
    final controller = build('default');
    await controller.load();
    expect(controller.shown, isTrue);
    expect(controller.plan!.allowances.single.label, 'day');
    expect(controller.plan!.keepGoingOnCredits, isFalse);
    expect(controller.loading, isFalse);
    controller.dispose();
  });

  test('a credits plan and an older server draw nothing', () async {
    gateway.state = (_) => {'ok': true, 'logged_in': true, 'plan_usage': null};
    final credits = build('default');
    await credits.load();
    expect(credits.shown, isFalse);
    expect(credits.failure, isNull);
    credits.dispose();

    gateway.state = (_) =>
        const GatewayRpcException(kGatewayMethodNotFound, 'unknown method');
    final old = build('default');
    await old.load();
    expect(old.shown, isFalse);
    expect(old.failure, isNull);
    old.dispose();
  });

  test('a failed read is shown, with the reason kept for the row', () async {
    gateway.state = (_) => const GatewayRpcException(4000, 'bad request');
    final controller = build('default');
    await controller.load();
    expect(controller.shown, isTrue);
    expect(controller.failure, CareFailureKind.refused);
    expect(controller.failureMessage, 'bad request');
    expect(controller.plan, isNull);
    controller.dispose();
  });

  test('an unauthorized read is left to the auth path', () async {
    gateway.state = (_) => const GatewayRpcException(401, 'unauthorized');
    final controller = build('default');
    await controller.load();
    expect(controller.shown, isFalse);
    expect(controller.failure, isNull);
    controller.dispose();
  });

  test('a profile change reads again and drops the old answer', () async {
    gateway.state = (profile) => windowState(
      gauges: [
        {'label': profile == 'default' ? 'day' : 'week', 'left_fraction': 0.5},
      ],
    );
    final controller = build('default');
    final old = gateway.holds['billing.state'] = Completer<void>();
    final first = controller.load();
    gateway.holds.remove('billing.state');
    controller.setProfile('work');
    await _settle();
    // The new profile's answer lands; the old one arrives after it and is
    // dropped.
    expect(controller.plan!.allowances.single.label, 'week');
    old.complete();
    await first;
    await _settle();
    expect(controller.plan!.allowances.single.label, 'week');
    expect(gateway.calls.map((c) => c.$2['profile']), ['default', 'work']);
    controller.dispose();
  });

  test('the switch sends once and moves on the server word', () async {
    gateway.state = (_) => windowState(keepGoing: gateway.lastToggled ?? false);
    gateway.toggle = (_, _) => {'ok': true};
    final controller = build('work');
    await controller.load();
    await controller.setKeepGoingOnCredits(true);
    final sent = gateway.calls
        .where((c) => c.$1 == 'billing.keep_going_on_credits')
        .toList();
    expect(sent.single.$2, {'profile': 'work', 'enabled': true});
    expect(controller.plan!.keepGoingOnCredits, isTrue);
    expect(controller.keepGoingFailure, isNull);
    expect(controller.keepGoingBusy, isFalse);
    controller.dispose();
  });

  test('a refusal leaves the switch and says why', () async {
    gateway.state = (_) => windowState();
    gateway.toggle = (_, _) => {'ok': false, 'error': 'insufficient_scope'};
    final controller = build('default');
    await controller.load();
    await controller.setKeepGoingOnCredits(true);
    expect(controller.plan!.keepGoingOnCredits, isFalse);
    expect(
      controller.keepGoingFailure,
      UsageAllowanceToggleOutcome.needsApproval,
    );
    controller.dispose();
  });

  test('one change at a time, and never the position it holds', () async {
    gateway.state = (_) => windowState(keepGoing: gateway.lastToggled ?? false);
    gateway.toggle = (_, _) => {'ok': true};
    final controller = build('default');
    await controller.load();
    final gate = gateway.holds['billing.keep_going_on_credits'] =
        Completer<void>();
    final first = controller.setKeepGoingOnCredits(true);
    expect(controller.keepGoingBusy, isTrue);
    // The second tap while the first is on its way sends nothing.
    await controller.setKeepGoingOnCredits(true);
    expect(
      gateway.calls.where((c) => c.$1 == 'billing.keep_going_on_credits'),
      hasLength(1),
    );
    gate.complete();
    gateway.holds.clear();
    await first;
    expect(controller.keepGoingBusy, isFalse);
    // The position it now holds is not sent again.
    await controller.setKeepGoingOnCredits(true);
    expect(
      gateway.calls.where((c) => c.$1 == 'billing.keep_going_on_credits'),
      hasLength(1),
    );
    controller.dispose();
  });

  test('a lost answer is reported and not resent', () async {
    gateway.state = (_) => windowState();
    gateway.toggle = (_, _) => const GatewayConnectionClosed();
    final controller = build('default');
    await controller.load();
    gateway.calls.clear();
    await controller.setKeepGoingOnCredits(true);
    expect(gateway.calls, hasLength(1));
    expect(controller.keepGoingFailure, UsageAllowanceToggleOutcome.offline);
    expect(controller.plan!.keepGoingOnCredits, isFalse);
    controller.dispose();
  });

  test(
    'a plan the server does not offer the setting for sends nothing',
    () async {
      gateway.state = (_) => windowState(keepGoing: null);
      final controller = build('default');
      await controller.load();
      await controller.setKeepGoingOnCredits(true);
      expect(
        gateway.calls.where((c) => c.$1 == 'billing.keep_going_on_credits'),
        isEmpty,
      );
      controller.dispose();
    },
  );

  test(
    'the spans carry outcomes and flags, never the plan or a figure',
    () async {
      gateway.state = (_) =>
          windowState(keepGoing: gateway.lastToggled ?? false);
      gateway.toggle = (_, _) => {'ok': true};
      final controller = build('work');
      await controller.load();
      await controller.setKeepGoingOnCredits(true);
      await _settle();
      controller.dispose();
      // The accepted change sends a fresh read after it.
      expect(tracer.spans.map((s) => s.name), [
        'server_care.allowances.fetch',
        'server_care.allowances.toggle',
        'server_care.allowances.fetch',
      ]);
      expect(tracer.spans.first.attributes, {
        'hermes.version': '0.23.0',
        'outcome': 'success',
      });
      expect(tracer.spans[1].attributes, {
        'hermes.version': '0.23.0',
        'enabled': true,
        'outcome': 'applied',
      });
      final text = tracer.spans.expand((s) => s.attributes.values).join(' ');
      expect(text, isNot(contains('Hermes')));
      expect(text, isNot(contains('work')));
    },
  );

  test('a failed read drops the figures it showed', () async {
    gateway.state = (_) => windowState();
    final controller = build('default');
    await controller.load();
    expect(controller.plan, isNotNull);
    expect(controller.plan!.allowances, isNotEmpty);

    gateway.state = (_) => const GatewayRpcException(4000, 'not now');
    await controller.load();
    expect(controller.plan, isNull);
    expect(controller.failure, CareFailureKind.refused);
    expect(controller.shown, isTrue);
    controller.dispose();
  });

  test(
    'a read that started before an accepted change cannot revert it',
    () async {
      gateway.state = (_) =>
          windowState(keepGoing: gateway.lastToggled ?? false);
      gateway.toggle = (_, _) => {'ok': true};
      final controller = build('default');
      await controller.load();
      expect(controller.plan!.keepGoingOnCredits, isFalse);

      final stale = gateway.holds['billing.state'] = Completer<void>();
      final read = controller.load();
      gateway.holds.remove('billing.state');
      await controller.setKeepGoingOnCredits(true);
      expect(controller.plan!.keepGoingOnCredits, isTrue);

      // The read that started first answers with the old position.
      stale.complete();
      await read;
      await _settle();
      expect(controller.plan!.keepGoingOnCredits, isTrue);
      expect(controller.keepGoingFailure, isNull);
      expect(controller.loading, isFalse);
      controller.dispose();
    },
  );

  test('a read older than a lost write cannot erase its notice', () async {
    gateway.state = (_) => windowState();
    gateway.toggle = (_, _) => const GatewayConnectionClosed();
    final controller = build('default');
    await controller.load();

    final held = gateway.holds['billing.state'] = Completer<void>();
    final read = controller.load();
    gateway.holds.remove('billing.state');
    await controller.setKeepGoingOnCredits(true);
    expect(controller.keepGoingFailure, UsageAllowanceToggleOutcome.offline);

    // The read that left before the write answers with the old plan.
    held.complete();
    await read;
    await _settle();
    expect(controller.keepGoingFailure, UsageAllowanceToggleOutcome.offline);
    expect(controller.loading, isFalse);
    controller.dispose();
  });

  test(
    'an accepted change forgets credits_pay until a fresh read says',
    () async {
      gateway.state = (_) => windowState(
        keepGoing: gateway.lastToggled ?? false,
        creditsPay: false,
      );
      gateway.toggle = (_, _) => {'ok': true};
      final controller = build('default');
      await controller.load();
      expect(controller.plan!.creditsPay, isFalse);

      final held = gateway.holds['billing.state'] = Completer<void>();
      await controller.setKeepGoingOnCredits(true);
      // The write landed; the old `credits_pay` no longer holds, and the fresh
      // read is on its way.
      expect(controller.plan!.keepGoingOnCredits, isTrue);
      expect(controller.plan!.creditsPay, isNull);
      expect(controller.loading, isTrue);

      gateway.holds.remove('billing.state');
      gateway.state = (_) => windowState(
        keepGoing: gateway.lastToggled ?? false,
        creditsPay: true,
      );
      held.complete();
      await _settle();
      expect(controller.plan!.creditsPay, isTrue);
      expect(controller.loading, isFalse);
      controller.dispose();
    },
  );

  test('a stale snapshot after a change keeps the acknowledgement', () async {
    // The server's cached account snapshot still holds the old position.
    gateway.state = (_) => windowState(keepGoing: false, creditsPay: false);
    gateway.toggle = (_, _) => {'ok': true};
    final controller = build('default');
    await controller.load();
    await controller.setKeepGoingOnCredits(true);
    await _settle();

    // The switch keeps the acknowledged position, and the old read's
    // `credits_pay` is not paired with it.
    expect(controller.plan!.keepGoingOnCredits, isTrue);
    expect(controller.plan!.creditsPay, isNull);
    expect(controller.keepGoingFailure, isNull);

    // A read the person asks for may correct it.
    await controller.load(recheck: true);
    expect(controller.plan!.keepGoingOnCredits, isFalse);
    expect(controller.plan!.creditsPay, isFalse);
    controller.dispose();
  });

  test(
    'an acknowledgement does not follow the person to another profile',
    () async {
      gateway.state = (_) => windowState(keepGoing: false);
      gateway.toggle = (_, _) => {'ok': true};
      final controller = build('default');
      await controller.load();
      await controller.setKeepGoingOnCredits(true);
      await _settle();
      expect(controller.plan!.keepGoingOnCredits, isTrue);

      controller.setProfile('work');
      await _settle();
      expect(controller.profile, 'work');
      expect(controller.plan!.keepGoingOnCredits, isFalse);
      controller.dispose();
    },
  );

  test(
    'an acknowledgement gives way when the server stops offering the setting',
    () async {
      var offered = true;
      gateway.state = (_) => offered
          ? windowState(keepGoing: false)
          : windowState(keepGoing: null);
      gateway.toggle = (_, _) {
        offered = false;
        return {'ok': true};
      };
      final controller = build('default');
      await controller.load();
      await controller.setKeepGoingOnCredits(true);
      await _settle();
      expect(controller.plan!.keepGoingOnCredits, isNull);
      controller.dispose();
    },
  );

  test(
    'an agreeing read ends the acknowledgement, so a reversal can show',
    () async {
      var serverOn = false;
      gateway.state = (_) => windowState(keepGoing: serverOn);
      gateway.toggle = (_, enabled) {
        serverOn = enabled;
        return {'ok': true};
      };
      final controller = build('default');
      await controller.load();
      await controller.setKeepGoingOnCredits(true);
      await _settle();
      // The read after the change agrees, so nothing is left to outrank.
      expect(controller.plan!.keepGoingOnCredits, isTrue);

      // Someone turns it off elsewhere; the next plain read must win.
      serverOn = false;
      await controller.load();
      expect(controller.plan!.keepGoingOnCredits, isFalse);
      expect(controller.plan!.creditsPay, isNotNull);
      controller.dispose();
    },
  );

  test('a plan with no allowances is still a plan', () async {
    gateway.state = (_) => windowState(gauges: <Object?>[]);
    final controller = build('default');
    await controller.load();
    expect(controller.shown, isTrue);
    expect(controller.plan!.allowances, isEmpty);
    controller.dispose();
  });
}

Future<void> _settle() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}
