import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/widgets/adaptive_dialog.dart';

import '../../../l10n/l10n.dart';
import '../../theme/platform_chrome.dart';
import '../../widgets/route_dismissal.dart';

class KanbanTextDialog extends StatefulWidget {
  const KanbanTextDialog({
    super.key,
    required this.title,
    required this.multiline,
    this.confirm,
    this.hint,
    this.initial,
    this.trim = true,
  });

  final String title;
  final String? hint;
  final String? initial;
  final String? confirm;
  final bool multiline;

  /// Trims the answer on confirm, as most callers want. A caller that must
  /// tell an untouched value from one whose whitespace was edited turns it
  /// off and normalizes the answer itself.
  final bool trim;

  @override
  State<KanbanTextDialog> createState() => _KanbanTextDialogState();
}

class _KanbanTextDialogState extends State<KanbanTextDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dialog = AppAlertDialog(
      title: Text(widget.title),
      content: AppDialogTextField(
        controller: _controller,
        hint: widget.hint,
        minLines: widget.multiline ? 3 : 1,
        maxLines: widget.multiline ? 6 : 1,
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.widgetsCancel),
        ),
        AppDialogAction(
          isDefault: true,
          onPressed: () => Navigator.pop(
            context,
            widget.trim ? _controller.text.trim() : _controller.text,
          ),
          child: Text(widget.confirm ?? context.l10n.widgetsOk),
        ),
      ],
    );
    // The macOS barrier is inert here, which also turns Esc off; the other
    // platforms keep what they had. The field autofocuses.
    return platformChromeOf(context) == PlatformChrome.macos
        ? DismissOnEscape(child: dialog)
        : dialog;
  }
}
