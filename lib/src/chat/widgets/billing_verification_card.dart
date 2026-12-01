import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/disclosure_tile.dart';
import '../billing_verification_controller.dart';

class BillingVerificationCard extends StatelessWidget {
  const BillingVerificationCard({
    super.key,
    required this.controller,
    this.initiallyOpen = false,
  });

  final BillingVerificationController controller;
  final bool initiallyOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.supported) return const SizedBox.shrink();
      final details = controller.verification;
      final generation = controller.generation;
      final l10n = context.l10n;
      final summary = switch (controller.status) {
        BillingVerificationStatus.idle => l10n.chatWidgetsBillingAccess,
        BillingVerificationStatus.pending => l10n.chatWidgetsBillingAwaiting,
        BillingVerificationStatus.granted => l10n.chatWidgetsBillingGranted,
        BillingVerificationStatus.refused => l10n.chatWidgetsBillingRefused,
        BillingVerificationStatus.unavailable =>
          l10n.chatWidgetsBillingUnavailable,
        BillingVerificationStatus.failed => l10n.chatWidgetsBillingFailed,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DisclosureTile(
            dense: true,
            initiallyExpanded: initiallyOpen,
            title: Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis),
            onExpansionChanged: (open) {
              if (open) controller.detailsOpened();
            },
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: BillingVerificationBody(
                  details: details,
                  locked: controller.locked,
                  message: controller.message,
                  retryPending:
                      controller.retryAt != null && !controller.canStart,
                  onCopy: controller.canCopyCode && details != null
                      ? () => controller.copyVerificationCode(
                          expectedDetails: details,
                          expectedGeneration: generation,
                        )
                      : null,
                  onOpen: controller.canOpenVerification && details != null
                      ? () => controller.openVerification(
                          expectedDetails: details,
                          expectedGeneration: generation,
                        )
                      : null,
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed: controller.canStart
                    ? () => controller.start(expectedGeneration: generation)
                    : null,
                child: Text(l10n.chatWidgetsBillingVerifyAction),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The details inside [BillingVerificationCard]: what verification grants,
/// the code and destination, Copy code and Open verification. A plain-model
/// widget; the card binds it to its controller.
class BillingVerificationBody extends StatelessWidget {
  const BillingVerificationBody({
    super.key,
    required this.details,
    this.locked = false,
    this.message,
    this.retryPending = false,
    this.onCopy,
    this.onOpen,
  });

  final BillingVerificationDetails? details;
  final bool locked;
  final String? message;

  /// Whether to say that retrying waits for the server's delay.
  final bool retryPending;

  /// Null disables Copy code.
  final VoidCallback? onCopy;

  /// Null disables Open verification.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final details = this.details;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.chatWidgetsBillingExplanation),
        if (locked)
          Text(l10n.chatWidgetsBillingLocked)
        else if (details == null)
          Text(l10n.chatWidgetsBillingNoDetails)
        else ...[
          SelectableText(details.userCode),
          if (details.browserUri case final uri?) ...[
            Text(l10n.chatWidgetsBrowserDestination(uri.host)),
            SelectableText(details.verificationUrl),
          ] else
            Text(l10n.chatWidgetsBrowserUnavailable),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(
                onPressed: onCopy,
                child: Text(l10n.chatWidgetsBillingCopyCode),
              ),
              TextButton(
                onPressed: onOpen,
                child: Text(l10n.chatWidgetsBillingOpen),
              ),
            ],
          ),
        ],
        if (message case final text?) Text(text),
        if (retryPending) Text(l10n.chatWidgetsBillingRetryPending),
      ],
    );
  }
}
