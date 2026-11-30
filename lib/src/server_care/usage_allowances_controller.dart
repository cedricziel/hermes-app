import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart';

import '../core/safe_notifier.dart';
import '../telemetry/telemetry.dart';
import 'care_result.dart';
import 'usage_allowances.dart';
import 'usage_allowances_repository.dart';

/// The Usage page's allowance state: the account's plan, the allowances in it
/// and the "Keep going on credits" setting.
///
/// A read names the profile the page shows; an answer for a profile that has
/// since been replaced is dropped. Plan names and allowance figures live only
/// in this object and the widgets built from it: they are not stored, logged
/// or put in a breadcrumb or a span.
class UsageAllowancesController extends ChangeNotifier with SafeNotifier {
  UsageAllowancesController({
    required this.repository,
    String? profile,
    this.telemetry = const ConnectionTelemetry(),
  }) : // A named parameter cannot be a private initializing formal.
       // ignore: prefer_initializing_formals
       _profile = profile;

  /// Null when the app holds no gateway socket: nothing is read and the
  /// section is not drawn.
  final UsageAllowancesRepository? repository;
  final ConnectionTelemetry telemetry;

  String? _profile;
  UsageAllowances? _plan;
  CareFailureKind? _failure;
  String? _failureMessage;
  bool _hidden = false;
  bool _loading = false;
  bool _keepGoingBusy = false;
  UsageAllowanceToggleOutcome? _keepGoingFailure;

  /// The position the server acknowledged, while the account snapshot a read
  /// serves may still be the one from before the write. Cleared by a read the
  /// person asks for, and by a read that agrees.
  bool? _acknowledged;

  int _generation = 0;

  String? get profile => _profile;

  /// The plan last read; null while the first read runs, after one failed and
  /// for an account without allowances.
  UsageAllowances? get plan => _plan;
  bool get loading => _loading;

  /// Why the last read failed; null when it succeeded.
  CareFailureKind? get failure => _failure;

  /// The server's own text for a refused read.
  String? get failureMessage => _failureMessage;

  bool get keepGoingBusy => _keepGoingBusy;

  /// Why the last change of the setting did not take; null when none did.
  UsageAllowanceToggleOutcome? get keepGoingFailure => _keepGoingFailure;

  /// Whether the section has anything to draw: a plan, or a read that failed
  /// in a way worth saying. A credits plan, an older server and an
  /// unauthorized answer draw nothing.
  bool get shown =>
      repository != null && !_hidden && (_plan != null || _failure != null);

  /// Reads the allowances for the page's profile. Nothing is read without one.
  ///
  /// [recheck] is a read the person asked for (Refresh, a pull, Try again): it
  /// may correct the switch, so a position the server acknowledged before it
  /// stops outranking the answer.
  Future<void> load({bool recheck = false}) async {
    final repository = this.repository;
    if (disposed || repository == null) return;
    if (recheck) _acknowledged = null;
    final profile = _profile;
    if (profile == null || profile.isEmpty) {
      _clear();
      return;
    }
    final generation = ++_generation;
    _loading = true;
    notifyListeners();
    Span? span;
    _quiet(
      () => span = telemetry.tracer?.startSpan(
        'server_care.allowances.fetch',
        attributes: telemetry.serverAttributes,
      ),
    );
    var outcome = 'obsolete';
    try {
      final result = await repository.read(profile: profile);
      if (generation != _generation || disposed) return;
      _loading = false;
      switch (result) {
        case CareOk(:final value):
          _plan = _withAcknowledged(value);
          _failure = null;
          _failureMessage = null;
          _hidden = _plan == null;
          _keepGoingFailure = null;
          outcome = value == null
              ? 'none'
              : value.allowances.isEmpty
              ? 'empty'
              : 'success';
        case CareUnsupported():
          _clear();
          outcome = 'unsupported';
        case CareFailed(:final kind, :final message):
          if (kind == CareFailureKind.unauthorized) {
            // The session is ending: the page's own auth path says so, not a
            // second row here.
            _clear();
            outcome = 'unauthorized';
          } else {
            _plan = null;
            _failure = kind;
            _failureMessage = message;
            _hidden = false;
            outcome = kind.name;
          }
      }
      notifyListeners();
    } finally {
      _quiet(() => span?.setAttribute('outcome', outcome));
      _quiet(() => span?.end());
    }
  }

  void setProfile(String? profile) {
    if (profile == _profile) return;
    _profile = profile;
    _clear();
    notifyListeners();
    load();
  }

  /// Changes the setting on the server, then moves the switch. Nothing is
  /// sent twice: a lost answer is reported and the switch stays where the
  /// last read put it.
  Future<void> setKeepGoingOnCredits(bool enabled) async {
    final repository = this.repository;
    final profile = _profile;
    final plan = _plan;
    if (disposed ||
        repository == null ||
        profile == null ||
        plan == null ||
        plan.keepGoingOnCredits == null ||
        _keepGoingBusy ||
        plan.keepGoingOnCredits == enabled) {
      return;
    }
    _keepGoingBusy = true;
    _keepGoingFailure = null;
    _acknowledged = null;
    // A read that left before this write cannot say what the write did: drop
    // it (and the loading flag it held) whether the answer is accepted or
    // lost, so an old plan cannot erase the line or reset the switch.
    _generation++;
    _loading = false;
    notifyListeners();
    Span? span;
    _quiet(
      () => span = telemetry.tracer?.startSpan(
        'server_care.allowances.toggle',
        attributes: {...telemetry.serverAttributes, 'enabled': enabled},
      ),
    );
    var outcome = 'obsolete';
    try {
      final result = await repository.setKeepGoingOnCredits(
        profile: profile,
        enabled: enabled,
      );
      if (disposed || profile != _profile) return;
      outcome = result.name;
      if (result == UsageAllowanceToggleOutcome.applied) {
        _acknowledged = enabled;
        _plan = _plan?.withKeepGoingOnCredits(enabled, creditsUnknown: true);
        // `credits_pay` moves with the setting; only a fresh read can say what
        // a full allowance now does, so one goes out after the acknowledgement.
        unawaited(load());
      } else {
        _keepGoingFailure = result;
      }
    } finally {
      if (!disposed && profile == _profile) {
        _keepGoingBusy = false;
        notifyListeners();
      }
      _quiet(() => span?.setAttribute('outcome', outcome));
      _quiet(() => span?.end());
    }
  }

  /// [plan] with the position the server acknowledged, while a read may serve
  /// an account snapshot from before the write. A read that agrees clears the
  /// acknowledgement; one that disagrees keeps it and forgets `credits_pay`,
  /// so the switch and the large-model caption never come from two sources.
  UsageAllowances? _withAcknowledged(UsageAllowances? plan) {
    final acknowledged = _acknowledged;
    if (plan == null || acknowledged == null) return plan;
    // A plan the server does not offer the setting for is the server's word,
    // not a stale snapshot: the switch goes.
    if (plan.keepGoingOnCredits == null ||
        plan.keepGoingOnCredits == acknowledged) {
      _acknowledged = null;
      return plan;
    }
    return plan.withKeepGoingOnCredits(acknowledged, creditsUnknown: true);
  }

  void _clear() {
    _plan = null;
    _failure = null;
    _failureMessage = null;
    _hidden = false;
    _keepGoingFailure = null;
    _keepGoingBusy = false;
    _acknowledged = null;
    // An answer still on its way belongs to what was replaced.
    _generation++;
    _loading = false;
  }

  static void _quiet(void Function() action) {
    try {
      action();
    } on Object {
      return;
    }
  }
}
