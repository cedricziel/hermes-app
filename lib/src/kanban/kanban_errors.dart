import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/widgets/dialog_presentation.dart';
import 'package:hermes_app/src/widgets/adaptive_dialog.dart';

import 'package:dio/dio.dart';

import '../../l10n/l10n.dart';
import '../telemetry/report_bug.dart';
import '../theme/platform_chrome.dart';
import '../widgets/route_dismissal.dart';
import 'kanban_board_controller.dart';
import 'kanban_repository.dart';
import 'widgets/kanban_text_dialog.dart';

/// Starts and runs a board create. The slug is reserved until a loaded list
/// shows it, and freed only when the plugin answered with a 4xx refusal; a
/// lost or 5xx answer may still have created the board, so the name stays
/// taken until a list read reconciles it, and the user is told the outcome
/// could not be confirmed. The status is read from the response itself, so a
/// refusal body the app does not recognize still counts.
Future<({bool ok, int create})> runKanbanBoardCreate(
  BuildContext context, {
  required KanbanRepository repository,
  required KanbanBoardController controller,
  required String slug,
  required String name,
}) async {
  void warn(String Function(AppLocalizations l10n) text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text(context.l10n))));
  }

  String unconfirmed(AppLocalizations l10n) =>
      l10n.kanbanBoardsCreateUnconfirmed;

  // A refresh may have failed, or another create may have taken the name,
  // while the form was open. Wait until no read is in flight, then check the
  // latest answer and reserve the slug before any further await.
  while (true) {
    await controller.boardsSettled;
    if (!controller.readingBoards) break;
  }
  if (!controller.boardsKnown) {
    warn((l10n) => l10n.kanbanBoardsCheckFailed);
    return (ok: false, create: -1);
  }
  if (controller.boardSlugTaken(slug)) {
    warn((l10n) => l10n.kanbanBoardsNameTaken);
    return (ok: false, create: -1);
  }
  final create = controller.beginBoardCreate(slug);

  try {
    await repository.createBoard(slug: slug, name: name);
    return (ok: true, create: create);
  } on KanbanException catch (e) {
    final status = e.status;
    if (status != null && status >= 400 && status < 500) {
      controller.releaseBoardSlug(slug);
      warn(
        (l10n) => e.message.isEmpty ? l10n.kanbanSomethingWentWrong : e.message,
      );
    } else {
      warn(unconfirmed);
    }
  } on DioException catch (e) {
    final status = e.response?.statusCode;
    if (status != null && status >= 400 && status < 500) {
      controller.releaseBoardSlug(slug);
      warn((l10n) => l10n.kanbanSomethingWentWrong);
    } else {
      warn(unconfirmed);
    }
  } on Object catch (e, stack) {
    reportBug(e, stack, 'a Kanban board create');
    warn(unconfirmed);
  }
  return (ok: false, create: create);
}

/// Runs a write, and tells the user why when the plugin refuses it. Returns
/// whether it went through.
Future<bool> runKanbanAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    return true;
  } on KanbanException catch (e) {
    if (context.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  } on Object catch (e, stack) {
    reportBug(e, stack, 'a Kanban action');
    if (context.mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text(context.l10n.kanbanSomethingWentWrong)),
      );
    }
  }
  return false;
}

/// Shows a Kanban dialog that has its own actions, through [showAppDialog].
///
/// A [textEntry] dialog makes the macOS barrier inert, so a stray click does
/// not throw away typed text. An inert barrier (that one, and iOS's own) turns
/// Esc off with it, so Esc is bound here on both Apple platforms and closes
/// the route; Material keeps what it had. [DismissOnEscape] binds it.
Future<T?> showKanbanDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool textEntry = false,
}) {
  final chrome = platformChromeOf(context);
  return showAppDialog<T>(
    context: context,
    barrierDismissible: textEntry && chrome == PlatformChrome.macos
        ? false
        : null,
    builder: (dialog) {
      if (chrome == PlatformChrome.material) return builder(dialog);
      return DismissOnEscape(autofocus: true, child: Builder(builder: builder));
    },
  );
}

/// Asks for a line of text; null when cancelled.
Future<String?> askKanbanText(
  BuildContext context, {
  required String title,
  String? hint,
  String? initial,
  String? confirm,
  bool multiline = false,
  bool trim = true,
}) => showAppDialog<String>(
  context: context,
  // A stray click on macOS must not throw away typed text; Esc and Cancel close.
  barrierDismissible: platformChromeOf(context) == PlatformChrome.macos
      ? false
      : null,
  builder: (_) => KanbanTextDialog(
    title: title,
    hint: hint,
    initial: initial,
    confirm: confirm,
    multiline: multiline,
    trim: trim,
  ),
);

Future<bool> confirmKanban(
  BuildContext context, {
  required String title,
  required String confirm,
}) => showConfirmDialog(
  context,
  title: title,
  confirmLabel: confirm,
  cancelLabel: context.l10n.widgetsCancel,
);
