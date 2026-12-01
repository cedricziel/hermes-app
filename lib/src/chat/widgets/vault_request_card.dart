import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../telemetry/report_bug.dart';
import '../../theme/app_icons.dart';
import '../chat_models.dart';
import 'input_card_frame.dart';

/// The agent asks for a credential through a masked prompt: a login to save
/// for the site it just visited, an external password manager's master
/// password, or a one-time code. The fields render as secure text fields and
/// the values travel only in the answer frame, never into the conversation.
/// "Not now" declines: Hermes carries on as if the user had declined there.
class VaultRequestCard extends StatefulWidget {
  const VaultRequestCard({
    super.key,
    required this.request,
    this.onAnswer,
    this.onSkip,
  });

  final VaultRequest request;

  /// Sends the value. Throwing means it did not go through. Without one the
  /// button is disabled.
  final Future<void> Function(String identifier, String password, String code)?
  onAnswer;

  /// Declines the request. Throwing means it did not go through. Without one
  /// the button is disabled.
  final Future<void> Function()? onSkip;

  @override
  State<VaultRequestCard> createState() => _VaultRequestCardState();
}

class _VaultRequestCardState extends State<VaultRequestCard> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  var _busy = false;
  var _failed = false;

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  bool get _canSend => switch (widget.request.kind) {
    VaultKind.saveLogin =>
      _identifier.text.trim().isNotEmpty && _password.text.isNotEmpty,
    VaultKind.unlock => _password.text.isNotEmpty,
    VaultKind.code => _code.text.trim().isNotEmpty,
  };

  Future<void> _send() async {
    if (_busy || !_canSend) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.onAnswer!(
        _identifier.text.trim(),
        _password.text,
        _code.text.trim(),
      );
      if (mounted) {
        // The values are on their way to Hermes; nothing of them may stay.
        _password.clear();
        _code.clear();
      }
    } on Object catch (e, stack) {
      reportBug(e, stack, 'a vault answer');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.onSkip!();
    } on Object catch (e, stack) {
      reportBug(e, stack, 'a vault skip');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _title(AppLocalizations l10n) => switch (widget.request.kind) {
    VaultKind.saveLogin => l10n.chatWidgetsVaultSaveTitle(widget.request.site),
    VaultKind.unlock => switch (_managerName(l10n)) {
      final name? => l10n.chatWidgetsVaultUnlockTitle(name),
      null => l10n.chatWidgetsVaultUnlockDefaultTitle,
    },
    VaultKind.code => l10n.chatWidgetsVaultCodeTitle(widget.request.site),
  };

  /// The password manager's own name, or null when Hermes sent none.
  String? _managerName(AppLocalizations l10n) =>
      widget.request.displayName.isEmpty ? null : widget.request.displayName;

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final l10n = context.l10n;
    final enabled = request.status == InputRequestStatus.pending;
    final actionable = enabled && widget.onAnswer != null;
    return InputCardFrame(
      icon: AppIcons.lock,
      title: _title(l10n),
      child: switch (request.status) {
        InputRequestStatus.expired => InputCardNote(
          l10n.chatWidgetsRequestTimedOut,
        ),
        InputRequestStatus.answered => InputCardNote(switch (request.kind) {
          VaultKind.saveLogin =>
            request.provided
                ? l10n.chatWidgetsVaultSaved(request.site)
                : l10n.chatWidgetsVaultSaveDeclined,
          VaultKind.unlock =>
            request.provided
                ? l10n.chatWidgetsVaultUnlocked(
                    _managerName(l10n) ?? l10n.chatWidgetsVaultManagerFallback,
                  )
                : l10n.chatWidgetsVaultUnlockDeclined,
          VaultKind.code =>
            request.provided
                ? l10n.chatWidgetsVaultCodeSent
                : l10n.chatWidgetsRequestSkipped,
        }),
        InputRequestStatus.pending => AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (request.kind == VaultKind.saveLogin) ...[
                if (request.origin.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      l10n.chatWidgetsVaultSaveExplanation(request.origin),
                    ),
                  ),
                TextField(
                  controller: _identifier,
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  enabled: actionable,
                  decoration: InputDecoration(
                    labelText: l10n.chatWidgetsVaultUsername,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
              ],
              if (request.kind == VaultKind.code) ...[
                if (request.hint.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(request.hint),
                  ),
                TextField(
                  controller: _code,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  textInputAction: TextInputAction.done,
                  keyboardType: TextInputType.visiblePassword,
                  enabled: actionable,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    labelText: l10n.chatWidgetsVaultCode,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ] else
                TextField(
                  controller: _password,
                  autofillHints: switch (request.kind) {
                    VaultKind.saveLogin => const [AutofillHints.password],
                    _ => const [],
                  },
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  enabled: actionable,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    labelText: switch (request.kind) {
                      VaultKind.saveLogin => l10n.chatWidgetsVaultPassword,
                      _ => l10n.chatWidgetsVaultMasterPassword,
                    },
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: !actionable || !_canSend || _busy ? null : _send,
                    child: Text(switch (request.kind) {
                      VaultKind.saveLogin => l10n.chatWidgetsVaultSaveAction,
                      VaultKind.unlock => l10n.chatWidgetsVaultUnlockAction,
                      VaultKind.code => l10n.chatWidgetsVaultSendCodeAction,
                    }),
                  ),
                  TextButton(
                    onPressed: !enabled || widget.onSkip == null || _busy
                        ? null
                        : _skip,
                    child: Text(l10n.chatWidgetsVaultNotNow),
                  ),
                ],
              ),
              if (_failed)
                InputCardNote(l10n.chatWidgetsAnswerFailed, error: true),
            ],
          ),
        ),
      },
    );
  }
}
