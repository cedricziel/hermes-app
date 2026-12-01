import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/widgets/adaptive_dialog.dart';

import '../../telemetry/report_bug.dart';
import '../../theme/app_icons.dart';
import '../chat_models.dart';
import 'input_card_frame.dart';
import '../../../l10n/l10n.dart';

/// The button text of each approval choice, here and in the Mac menu bar item.
String approvalChoiceLabel(AppLocalizations l10n, String choice) =>
    switch (choice) {
      'once' => l10n.chatWidgetsApprovalAllowOnce,
      'session' => l10n.chatWidgetsApprovalAllowSession,
      'always' => l10n.chatWidgetsApprovalAlwaysAllow,
      'deny' => l10n.chatWidgetsApprovalDeny,
      _ => choice,
    };

/// The four choices Hermes defines; the agent can send any other string.
const approvalChoices = {'once', 'session', 'always', 'deny'};

String? _outcomeLabel(AppLocalizations l10n, String? choice) =>
    switch (choice) {
      'once' => l10n.chatWidgetsApprovalAllowedOnce,
      'session' => l10n.chatWidgetsApprovalAllowedSession,
      'always' => l10n.chatWidgetsApprovalAlwaysAllowed,
      'deny' => l10n.chatWidgetsApprovalDenied,
      _ => null,
    };

/// Offered when the agent sends no choices, so the card never has no way to
/// answer. Nothing broader than a single allow is granted by default.
const _defaultChoices = ['once', 'deny'];

/// The choices the card for [request] offers: what the agent listed, or the
/// narrowest pair when it listed none.
List<String> offeredApprovalChoices(ApprovalRequest request) =>
    request.choices.isEmpty ? _defaultChoices : request.choices;

/// Asks before an approval is answered "always", which grants more than the
/// command in front of the user.
Future<bool> confirmAlwaysAllow(BuildContext context) {
  final l10n = context.l10n;
  return showConfirmDialog(
    context,
    title: l10n.chatWidgetsApprovalConfirmTitle,
    message: l10n.chatWidgetsApprovalConfirmMessage,
    confirmLabel: l10n.chatWidgetsApprovalConfirmAction,
  );
}

/// The agent wants to run something and waits for the user to allow or deny
/// it. Once answered or expired the buttons give way to the outcome.
class ApprovalCard extends StatefulWidget {
  const ApprovalCard({super.key, required this.request, this.onAnswer});

  final ApprovalRequest request;

  /// Sends the choice. Throwing means it did not go through. Without one the
  /// buttons are disabled.
  final Future<void> Function(String choice)? onAnswer;

  @override
  State<ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends State<ApprovalCard> {
  var _busy = false;
  var _failed = false;

  Future<void> _choose(String choice) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (choice == 'always' && !await confirmAlwaysAllow(context)) return;
      if (!mounted) return;
      await widget.onAnswer!(choice);
    } on Object catch (e, stack) {
      reportBug(e, stack, 'an approval answer');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _button(String choice, AppLocalizations l10n) {
    final onPressed = _busy || widget.onAnswer == null
        ? null
        : () => _choose(choice);
    final label = Text(approvalChoiceLabel(l10n, choice));
    return switch (choice) {
      'once' => FilledButton.tonal(onPressed: onPressed, child: label),
      'deny' => TextButton(onPressed: onPressed, child: label),
      _ => OutlinedButton(onPressed: onPressed, child: label),
    };
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return InputCardFrame(
      icon: AppIcons.shield,
      title: l10n.chatWidgetsApprovalTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (request.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(request.description),
            ),
          if (request.command.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: scheme.outline),
              ),
              child: SelectableText(
                request.command,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
              ),
            ),
          const SizedBox(height: 10),
          switch (request.status) {
            InputRequestStatus.pending => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final choice in offeredApprovalChoices(request))
                  _button(choice, l10n),
              ],
            ),
            InputRequestStatus.answered => InputCardNote(
              _outcomeLabel(l10n, request.choice) ??
                  l10n.chatWidgetsApprovalAnswered,
            ),
            InputRequestStatus.expired => InputCardNote(
              l10n.chatWidgetsRequestTimedOut,
            ),
          },
          if (_failed && request.status == InputRequestStatus.pending)
            InputCardNote(l10n.chatWidgetsAnswerFailed, error: true),
        ],
      ),
    );
  }
}
