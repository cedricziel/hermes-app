import 'json_read.dart';

/// How a gauge's bar is coloured: Hermes' own `style`, computed from what is
/// left (`red` under 20%, `yellow` under 50%, `green` above).
enum UsageAllowanceStyle {
  ok,
  warning,
  danger,

  /// The server sent a style this app does not know: a neutral bar, not a
  /// healthy one.
  unknown;

  static UsageAllowanceStyle read(Object? value) => switch (value) {
    'green' => ok,
    'yellow' => warning,
    'red' => danger,
    _ => unknown,
  };
}

/// How a change of the "Keep going on credits" setting ended.
enum UsageAllowanceToggleOutcome {
  applied,

  /// The server wants the `billing:manage` scope and would run a step-up
  /// approval; this app does not start one.
  needsApproval,

  /// The server's gateway has no such method.
  unsupported,

  /// The socket closed or the call timed out: the change may or may not have
  /// been made, and it is not resent.
  offline,

  /// Another refusal, or one of the server's own error envelopes.
  refused,

  /// An answer that cannot be read.
  unreadable,
}

/// One allowance of a usage-window plan: how much of it is left and when it
/// refills (`PlanUsageGauge` on `billing.state`'s `plan_usage`).
class UsageAllowance {
  const UsageAllowance({
    required this.label,
    this.title,
    this.leftFraction,
    this.resetsAt,
    this.scope = 'all',
    this.style = UsageAllowanceStyle.unknown,
  });

  /// The server's id: `day`, `week`, `month`, `top_tier` or a new one.
  final String label;

  /// The server's display fallback for an id the app has no word for.
  final String? title;

  /// The share that is left, 0 to 1; unknown when the server sent none.
  final double? leftFraction;

  /// When this allowance refills; unknown when the server sent none.
  final DateTime? resetsAt;

  /// `all`: a full one stops every paid model. `top_tier`: only the large
  /// models.
  final String scope;
  final UsageAllowanceStyle style;

  bool get topTierOnly => scope == 'top_tier';

  /// True only when the server said nothing is left; an unknown share is not
  /// an exhausted one.
  bool get isExhausted => (leftFraction ?? 1) <= 0;

  /// The share used, 0 to 1, which is what every bar fills with; null when the
  /// server did not say how much is left.
  double? get usedFraction {
    final left = leftFraction;
    if (left == null) return null;
    return (1 - left).clamp(0.0, 1.0);
  }

  /// A gauge without a label has nothing to be titled with and is skipped.
  static UsageAllowance? parse(Object? value) {
    final row = readMap(value);
    if (row == null) return null;
    final label = readString(row['label'])?.trim();
    if (label == null || label.isEmpty) return null;
    final title = readString(row['title'])?.trim();
    final resetsAtMs = readInt(row['resets_at_ms']);
    final scope = readString(row['scope']);
    return UsageAllowance(
      label: label,
      title: title == null || title.isEmpty ? null : title,
      leftFraction: readDouble(row['left_fraction']),
      resetsAt: resetsAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(resetsAtMs, isUtc: true),
      scope: scope == null || scope.isEmpty ? 'all' : scope,
      style: UsageAllowanceStyle.read(row['style']),
    );
  }
}

/// What `billing.state` says about a usage-window plan: its allowances, its
/// name, whether it is paused, and what a full one does with credits.
class UsageAllowances {
  const UsageAllowances({
    required this.allowances,
    this.plan,
    this.pausedReason,
    this.creditsPay,
    this.keepGoingOnCredits,
  });

  /// In the server's order.
  final List<UsageAllowance> allowances;

  /// The plan's name; null when the server sends none.
  final String? plan;

  /// Set while included usage is paused; `payment_past_due` means the plan's
  /// payment failed.
  final String? pausedReason;

  /// Past a full allowance, does a turn bill top-up credits: true (keep going
  /// is on and a balance is left), false (it stops), null (the server did not
  /// say).
  final bool? creditsPay;

  /// The account setting; null when the server does not offer it (another
  /// plan, or a member who may not change it).
  final bool? keepGoingOnCredits;

  bool get isPaused => pausedReason != null;

  /// The pause this platform names on its own; any other reason is a pause
  /// with neutral words.
  bool get paymentPastDue => pausedReason == 'payment_past_due';

  /// A copy with the switch at [enabled]. [creditsUnknown] forgets
  /// `creditsPay`: the setting moves it (a full allowance bills credits only
  /// while it is on and a balance is left), so only a fresh read can say what
  /// happens next.
  UsageAllowances withKeepGoingOnCredits(
    bool enabled, {
    bool creditsUnknown = false,
  }) => UsageAllowances(
    allowances: allowances,
    plan: plan,
    pausedReason: pausedReason,
    creditsPay: creditsUnknown ? null : creditsPay,
    keepGoingOnCredits: enabled,
  );

  /// The plan a `billing.state` result reports, or null when the account is
  /// not on a usage-window plan (a credit plan, a logged-out answer) or the
  /// value is not a map. A plan with no allowances is still a plan.
  static UsageAllowances? parse(Object? value) {
    final root = readMap(value);
    if (root == null || readBool(root['logged_in']) == false) return null;
    final planUsage = readMap(root['plan_usage']);
    if (planUsage == null || readString(planUsage['kind']) != 'usage_window') {
      return null;
    }
    final plan = readString(planUsage['plan'])?.trim();
    return UsageAllowances(
      allowances: [
        for (final row in readMaps(planUsage['gauges']))
          ?UsageAllowance.parse(row),
      ],
      plan: plan == null || plan.isEmpty ? null : plan,
      pausedReason: readString(planUsage['paused_reason']),
      creditsPay: readBool(planUsage['credits_pay']),
      keepGoingOnCredits: readBool(root['keep_going_on_credits']),
    );
  }
}
