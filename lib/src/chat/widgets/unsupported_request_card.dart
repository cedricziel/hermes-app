import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../telemetry/report_bug.dart';
import '../../theme/app_icons.dart';
import '../chat_models.dart';
import 'input_card_frame.dart';

/// The agent waits on something this app cannot ask for yet. The card says
/// what and where to answer it and lets the user skip it; it never collects a
/// value.
class UnsupportedRequestCard extends StatefulWidget {
  const UnsupportedRequestCard({super.key, required this.request, this.onSkip});

  final UnsupportedRequest request;

  /// Tells Hermes to carry on without the value. Throwing means it did not go
  /// through. Without one the button is disabled.
  final Future<void> Function()? onSkip;

  @override
  State<UnsupportedRequestCard> createState() => _UnsupportedRequestCardState();
}

class _UnsupportedRequestCardState extends State<UnsupportedRequestCard> {
  var _busy = false;
  var _failed = false;

  Future<void> _skip() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.onSkip!();
    } on Object catch (e, stack) {
      reportBug(e, stack, 'an unsupported request skip');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final l10n = context.l10n;
    final asked = switch (request.kind) {
      UnsupportedKind.secret => l10n.chatWidgetsUnsupportedSecret,
      UnsupportedKind.sudo => l10n.chatWidgetsUnsupportedSudo,
    };
    return InputCardFrame(
      icon: AppIcons.lock,
      title: l10n.chatWidgetsUnsupportedTitle,
      child: switch (request.status) {
        InputRequestStatus.expired => InputCardNote(
          l10n.chatWidgetsRequestTimedOut,
        ),
        InputRequestStatus.answered => InputCardNote(
          l10n.chatWidgetsRequestSkipped,
        ),
        InputRequestStatus.pending => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.chatWidgetsUnsupportedBody(asked)),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy || widget.onSkip == null ? null : _skip,
              child: Text(l10n.chatWidgetsRequestSkip),
            ),
            if (_failed)
              Text(
                l10n.chatWidgetsAnswerFailed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      },
    );
  }
}
