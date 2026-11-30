import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../../api/server_refusal.dart';
import '../profile_create_unconfirmed.dart';
import '../session_binding.dart';
import '../../telemetry/report_bug.dart';
import '../../../l10n/l10n.dart';
import '../../theme/platform_chrome.dart';
import '../../widgets/adaptive_dialog.dart';
import '../../widgets/dialog_presentation.dart';
import '../../widgets/grouped_dialog.dart';
import '../../widgets/grouped_form.dart';
import '../../widgets/grouped_list.dart';

typedef NewProfile = ({String name, String description});

/// Asks for the name and an optional description of a new profile; null
/// when cancelled.
Future<NewProfile?> showNewProfileDialog(BuildContext context) =>
    showDialog<NewProfile>(
      context: context,
      barrierDismissible: !platformChromeOf(context).isApple,
      builder: (_) => const _NewProfileDialog(),
    );

/// Hermes names a profile like a directory: letters, digits, `-` and `_`.
final _validName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$');

class _NewProfileDialog extends StatefulWidget {
  const _NewProfileDialog();

  @override
  State<_NewProfileDialog> createState() => _NewProfileDialogState();
}

class _NewProfileDialogState extends State<_NewProfileDialog> {
  final _name = TextEditingController();
  final _description = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _valid => _validName.hasMatch(_name.text.trim());

  void _save() {
    if (!_valid) return;
    Navigator.of(context)
        .pop((name: _name.text.trim(), description: _description.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return GroupedDialog(
      title: 'New Profile',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => FilledButton(
            onPressed: _valid ? _save : null,
            child: const Text('Create'),
          ),
        ),
      ],
      children: [
        GroupedSection(
          footer: 'Use letters, numbers, hyphens, or underscores. Start with a letter or number.',
          children: [
            GroupedTextFieldRow(
              key: const Key('new-profile-name'),
              label: 'Name',
              hint: 'writer',
              controller: _name,
              autofocus: true,
              autocorrect: false,
              onSubmitted: (_) => _save(),
            ),
            GroupedTextFieldRow(
              key: const Key('new-profile-description'),
              label: 'Description',
              controller: _description,
              minLines: 3,
              maxLines: 5,
            ),
          ],
        ),
      ],
    );
  }
}

/// Asks for a new profile's name and makes it with [create], saying why when
/// the dashboard refuses.
Future<void> createProfile(
  BuildContext context,
  Future<void> Function(String name, {String? description}) create, {
  bool Function()? isShown,
  SessionBinding? session,
  ValueChanged<String>? onFailure,
  VoidCallback? onSuccess,
  void Function(Object submission)? onSubmitted,
  bool Function(Object submission)? isCurrent,
}) async {
  final created = await showNewProfileDialog(context);
  if (created == null || !context.mounted) return;
  // The form was open for a while: the session this request belongs to is the
  // one it is submitted under.
  final stamp = session?.capture();
  final submission = Object();
  onSubmitted?.call(submission);
  final l10n = context.l10n;
  try {
    await create(created.name, description: created.description);
    // The page that asked may be gone, or its session: then nothing changed
    // for anyone still looking.
    if (isCurrent != null && !isCurrent(submission)) return;
    if (!context.mounted ||
        (session != null && stamp != null && !session.holds(stamp)) ||
        (isShown != null && !isShown()) ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      return;
    }
    onSuccess?.call();
  } on Object catch (error, stack) {
    reportBug(error, stack, 'a profile create');
    // The screen that asked may be gone, replaced, or behind another
    // destination of the shell (those share one route): its message would
    // land on what is in front now.
    if (!context.mounted ||
        (session != null && stamp != null && !session.holds(stamp)) ||
        (isShown != null && !isShown()) ||
        !(ModalRoute.isCurrentOf(context) ?? true) ||
        !Visibility.of(context)) {
      return;
    }
    if (isCurrent != null && !isCurrent(submission)) return;
    final reason = serverRefusalDetail(error);
    // The dashboard's own sentence can be a paragraph: a snack bar cuts it
    // off at the largest text size, so it gets a dialog whose text scrolls.
    if (reason != null) {
      await showProfileCreateFailure(context, reason);
      return;
    }
    final wording = _failedInWords(error, l10n);
    if (onFailure != null) {
      onFailure(wording);
      return;
    }
    // A caller with no page of its own (the sidebar switcher) gets a dialog:
    // it cannot queue behind another notice or follow the person elsewhere.
    await showProfileCreateFailure(context, wording);
  }
}

/// Says why the dashboard refused a new profile, in its own words, where the
/// whole of a long reason stays reachable at the largest text size.
Future<void> showProfileCreateFailure(BuildContext context, String reason) {
  final l10n = context.l10n;
  return showAppDialog<void>(
    context: context,
    builder: (dialog) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): () =>
            Navigator.pop(dialog),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
            Navigator.pop(dialog),
      },
      child: Focus(
        autofocus: true,
        child: AppAlertDialog(
          scrollable: true,
          title: Text(l10n.profilesCreateFailedTitle),
          content: Text(reason),
          actions: [
            AppDialogAction(
              isDefault: true,
              onPressed: () => Navigator.pop(dialog),
              child: Text(l10n.widgetsOk),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What to say when the server gave no reason of its own: whether it answered,
/// and with which status. A create that got no answer may still have been
/// carried out, and it is never sent again.
String _failedInWords(Object error, AppLocalizations l10n) => switch (error) {
  DioException(:final response?) => l10n.profilesCreateRefused(
    response.statusCode ?? 0,
  ),
  DioException() ||
  ProfileCreateUnconfirmed() => l10n.profilesCreateUnconfirmed,
  _ => l10n.profilesCreateFailed,
};
