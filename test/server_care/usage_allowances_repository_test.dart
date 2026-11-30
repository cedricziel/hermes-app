import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/server_care/care_result.dart';
import 'package:hermes_app/src/server_care/usage_allowances.dart';
import 'package:hermes_app/src/server_care/usage_allowances_repository.dart';

void main() {
  Map<String, Object?> windowState({bool? keepGoing = false}) => {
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
          'resets_at_ms': 1795000000000,
          'scope': 'all',
          'title': '',
        },
      ],
      'paused_reason': null,
      'credits_pay': true,
    },
  };

  group('read', () {
    late List<(String, Map<String, Object?>)> calls;
    late List<Duration> timeouts;

    UsageAllowancesRepository repositoryAnswering(
      Object? Function(String, Map<String, Object?>) answer,
    ) {
      calls = [];
      timeouts = [];
      return UsageAllowancesRepository((
        method,
        params, {
        required timeout,
      }) async {
        calls.add((method, params));
        timeouts.add(timeout);
        final value = answer(method, params);
        if (value is Exception) throw value;
        return value as Map<String, Object?>;
      });
    }

    test('asks billing.state for the page profile', () async {
      final repository = repositoryAnswering((_, _) => windowState());
      final result = await repository.read(profile: 'work');
      expect(calls.single.$1, 'billing.state');
      expect(calls.single.$2, {'profile': 'work'});
      // Its own deadline, below the socket's 30 s, so a slow view never
      // closes the connection a reply is streaming on.
      expect(timeouts.single, kUsageAllowanceTimeout);
      expect(timeouts.single, lessThan(const Duration(seconds: 30)));
      expect(result, isA<CareOk<UsageAllowances?>>());
      final plan = (result as CareOk<UsageAllowances?>).value!;
      expect(plan.plan, 'Hermes Max');
      expect(plan.allowances.single.label, 'day');
      expect(plan.keepGoingOnCredits, isFalse);
    });

    test('a credits plan is an answer, not a failure', () async {
      final repository = repositoryAnswering(
        (_, _) => {
          'ok': true,
          'logged_in': true,
          'keep_going_on_credits': null,
          'plan_usage': null,
        },
      );
      final result = await repository.read(profile: 'default');
      expect(result, isA<CareOk<UsageAllowances?>>());
      expect((result as CareOk<UsageAllowances?>).value, isNull);
    });

    test("a server's false answer keeps its own text", () async {
      // `billing.state`'s `error` is Hermes' text for a failed read; the
      // write's `error`/`code` are the kinds that carry codes.
      final repository = repositoryAnswering(
        (_, _) => {'ok': false, 'error': 'could not load billing state'},
      );
      final result = await repository.read(profile: 'default');
      expect(result, isA<CareFailed<UsageAllowances?>>());
      final failed = result as CareFailed<UsageAllowances?>;
      expect(failed.kind, CareFailureKind.refused);
      expect(failed.message, 'could not load billing state');
    });

    test('a server without the method is unsupported, not an error', () async {
      final repository = repositoryAnswering(
        (_, _) => const GatewayRpcException(kGatewayMethodNotFound, 'unknown'),
      );
      expect(
        await repository.read(profile: 'default'),
        isA<CareUnsupported<UsageAllowances?>>(),
      );
    });

    test('another JSON-RPC error keeps the server text', () async {
      final repository = repositoryAnswering(
        (_, _) => const GatewayRpcException(4007, 'session not found'),
      );
      final result = await repository.read(profile: 'default');
      expect(result, isA<CareFailed<UsageAllowances?>>());
      expect(
        (result as CareFailed<UsageAllowances?>).message,
        'session not found',
      );
    });

    test('a kept-connection timeout is offline, and its own flag', () async {
      final result = await repositoryAnswering(
        (_, _) => const GatewayRequestTimeout(),
      ).read(profile: 'default');
      final failed = result as CareFailed<UsageAllowances?>;
      expect(failed.kind, CareFailureKind.offline);
      expect(failed.timedOut, isTrue);
    });

    test('a closed socket and a timeout are offline', () async {
      final closed = await repositoryAnswering(
        (_, _) => const GatewayConnectionClosed(),
      ).read(profile: 'default');
      final closedFailure = closed as CareFailed<UsageAllowances?>;
      expect(closedFailure.kind, CareFailureKind.offline);
      expect(closedFailure.timedOut, isFalse);

      final timedOut = await repositoryAnswering(
        (_, _) => TimeoutException('no answer'),
      ).read(profile: 'default');
      final timedOutFailure = timedOut as CareFailed<UsageAllowances?>;
      expect(timedOutFailure.kind, CareFailureKind.offline);
      expect(timedOutFailure.timedOut, isTrue);
    });

    test('an unexpected failure is unreadable, never a crash', () async {
      final repository = repositoryAnswering((_, _) => StateError('bad'));
      final result = await repository.read(profile: 'default');
      expect(
        (result as CareFailed<UsageAllowances?>).kind,
        CareFailureKind.unreadable,
      );
    });
  });

  group('setKeepGoingOnCredits', () {
    late List<(String, Map<String, Object?>)> calls;
    late List<Duration> timeouts;

    UsageAllowancesRepository repositoryAnswering(
      Object? Function(String, Map<String, Object?>) answer,
    ) {
      calls = [];
      timeouts = [];
      return UsageAllowancesRepository((
        method,
        params, {
        required timeout,
      }) async {
        calls.add((method, params));
        timeouts.add(timeout);
        final value = answer(method, params);
        if (value is Exception) throw value;
        return value as Map<String, Object?>;
      });
    }

    test('sends one call with the profile and the position', () async {
      final repository = repositoryAnswering((_, _) => {'ok': true});
      expect(
        await repository.setKeepGoingOnCredits(profile: 'work', enabled: true),
        UsageAllowanceToggleOutcome.applied,
      );
      expect(calls.single.$1, 'billing.keep_going_on_credits');
      expect(calls.single.$2, {'profile': 'work', 'enabled': true});
      expect(timeouts.single, kUsageAllowanceTimeout);
      expect(timeouts.single, lessThan(const Duration(seconds: 30)));
    });

    test('a scope refusal needs approval', () async {
      final repository = repositoryAnswering(
        (_, _) => {'ok': false, 'error': 'insufficient_scope'},
      );
      expect(
        await repository.setKeepGoingOnCredits(
          profile: 'default',
          enabled: false,
        ),
        UsageAllowanceToggleOutcome.needsApproval,
      );
    });

    test('a scope refusal in the result code needs approval too', () async {
      final repository = repositoryAnswering(
        (_, _) => {'ok': false, 'code': 'insufficient_scope'},
      );
      expect(
        await repository.setKeepGoingOnCredits(
          profile: 'default',
          enabled: true,
        ),
        UsageAllowanceToggleOutcome.needsApproval,
      );
    });

    test('a kept-connection timeout on the write is offline', () async {
      final repository = repositoryAnswering(
        (_, _) => const GatewayRequestTimeout(),
      );
      expect(
        await repository.setKeepGoingOnCredits(
          profile: 'default',
          enabled: true,
        ),
        UsageAllowanceToggleOutcome.offline,
      );
    });

    test('a JSON-RPC scope refusal needs approval too', () async {
      final repository = repositoryAnswering(
        (_, _) => const GatewayRpcException(4030, 'billing:manage required', {
          'code': 'insufficient_scope',
        }),
      );
      expect(
        await repository.setKeepGoingOnCredits(
          profile: 'default',
          enabled: true,
        ),
        UsageAllowanceToggleOutcome.needsApproval,
      );
    });

    test('other answers are refusals, unknown methods or losses', () async {
      expect(
        await repositoryAnswering((_, _) => {'ok': false})
            .setKeepGoingOnCredits(profile: 'default', enabled: true),
        UsageAllowanceToggleOutcome.refused,
      );
      expect(
        await repositoryAnswering(
          (_, _) => const GatewayRpcException(kGatewayMethodNotFound, 'x'),
        ).setKeepGoingOnCredits(profile: 'default', enabled: true),
        UsageAllowanceToggleOutcome.unsupported,
      );
      expect(
        await repositoryAnswering((_, _) => const GatewayConnectionClosed())
            .setKeepGoingOnCredits(profile: 'default', enabled: true),
        UsageAllowanceToggleOutcome.offline,
      );
      expect(
        await repositoryAnswering((_, _) => TimeoutException('gone'))
            .setKeepGoingOnCredits(profile: 'default', enabled: true),
        UsageAllowanceToggleOutcome.offline,
      );
    });
  });
}
