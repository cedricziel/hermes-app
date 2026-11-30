import 'dart:async';

import '../chat/gateway/gateway_rpc_client.dart';
import 'care_result.dart';
import 'json_read.dart';
import 'usage_allowances.dart';

/// How long one allowance call may take. Below the socket's own 30 s request
/// timeout, so a slow billing view ends on its own deadline and leaves the
/// connection, and any reply running on it, alone
/// (`GatewayRequester.requestKeepingConnection`).
const kUsageAllowanceTimeout = Duration(seconds: 20);

/// The gateway call the allowance read and write use, on the shared socket
/// without closing it when one call overruns.
typedef UsageAllowanceRequest = Future<Map<String, Object?>> Function(
  String method,
  Map<String, Object?> params, {
  required Duration timeout,
});

/// Reads the allowances of the account's plan and changes the setting that
/// lets paid models continue on credits.
///
/// Both calls go over the gateway socket with the profile the Usage page
/// shows; nothing here holds a token, a plan name or a figure.
class UsageAllowancesRepository {
  UsageAllowancesRepository(this._request);

  final UsageAllowanceRequest _request;

  /// `billing.state` for [profile]: the allowance plan, or null when the
  /// account is not on a usage-window plan.
  Future<CareResult<UsageAllowances?>> read({required String profile}) async {
    try {
      final result = await _request('billing.state', {
        'profile': profile,
      }, timeout: kUsageAllowanceTimeout);
      if (readBool(result['ok']) == false) {
        // `billing.state`'s `error` is Hermes' own text for a failed read
        // (`str(exc)` or "could not load … state"), unlike the write's
        // `error`/`code`, which are kinds the switch interprets.
        return CareFailed(
          CareFailureKind.refused,
          message: readString(result['error']),
        );
      }
      return CareOk(UsageAllowances.parse(result));
    } on GatewayRpcException catch (e) {
      if (e.code == kGatewayMethodNotFound) return const CareUnsupported();
      if (e.code == 401 || e.code == 403) {
        return const CareFailed(CareFailureKind.unauthorized);
      }
      return CareFailed(CareFailureKind.refused, message: e.message);
    } on GatewayRequestTimeout {
      return const CareFailed(CareFailureKind.offline, timedOut: true);
    } on TimeoutException {
      return const CareFailed(CareFailureKind.offline, timedOut: true);
    } on GatewayConnectionClosed {
      return const CareFailed(CareFailureKind.offline);
    } on Object {
      return const CareFailed(CareFailureKind.unreadable);
    }
  }

  /// `billing.keep_going_on_credits` for [profile]. A write: a lost answer is
  /// reported, never retried.
  Future<UsageAllowanceToggleOutcome> setKeepGoingOnCredits({
    required String profile,
    required bool enabled,
  }) async {
    try {
      final result = await _request('billing.keep_going_on_credits', {
        'profile': profile,
        'enabled': enabled,
      }, timeout: kUsageAllowanceTimeout);
      if (readBool(result['ok']) == true) {
        return UsageAllowanceToggleOutcome.applied;
      }
      // A scope refusal lands in `error`, and some servers answer in `code`.
      const scope = 'insufficient_scope';
      if (readString(result['error']) == scope ||
          readString(result['code']) == scope) {
        return UsageAllowanceToggleOutcome.needsApproval;
      }
      return UsageAllowanceToggleOutcome.refused;
    } on GatewayRpcException catch (e) {
      if (e.code == kGatewayMethodNotFound) {
        return UsageAllowanceToggleOutcome.unsupported;
      }
      // `dataCode` is already `data['code']` when it is a string.
      final code = e.dataCode ?? readString(e.data?['error']);
      if (code == 'insufficient_scope') {
        return UsageAllowanceToggleOutcome.needsApproval;
      }
      return UsageAllowanceToggleOutcome.refused;
    } on GatewayRequestTimeout {
      return UsageAllowanceToggleOutcome.offline;
    } on TimeoutException {
      return UsageAllowanceToggleOutcome.offline;
    } on GatewayConnectionClosed {
      return UsageAllowanceToggleOutcome.offline;
    } on Object {
      return UsageAllowanceToggleOutcome.unreadable;
    }
  }
}
