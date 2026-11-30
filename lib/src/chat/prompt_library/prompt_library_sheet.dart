import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../app_lock/app_lock_controller.dart';
import '../../telemetry/breadcrumbs.dart';
import '../../theme/breakpoints.dart';
import '../../widgets/adaptive_dialog.dart';
import '../../widgets/adaptive_sheet.dart';
import '../../widgets/route_dismissal.dart';
import 'prompt_library_models.dart';
import 'prompt_library_store.dart';
import 'saved_prompt.dart';
import 'widgets/prompt_library_editor.dart';
import 'widgets/prompt_library_view.dart';

/// Opens the prompt library over the chat, as a sheet on phones and a dialog
/// on the Mac and wide windows.
///
/// [draft] is the composer's text when the sheet opened: a non-empty one
/// offers "Save current text", and it is never changed here. [onInsert] gets
/// the body of the prompt the user inserted; the caller puts it into the
/// composer, and this function never sends anything. [lock] closes the sheet
/// and its editor when App Lock covers the app.
Future<void> showPromptLibrary(
  BuildContext context, {
  required PromptLibraryStore store,
  required String draft,
  required ValueChanged<String> onInsert,
  AppLockController? lock,
  Breadcrumbs breadcrumbs = Breadcrumbs.none,
}) async {
  if (!store.loaded) {
    await store.load();
  }
  if (!context.mounted) return;
  breadcrumbs('chat.prompt_library.opened', {
    'source': 'composer',
    'count': _countBucket(store.count),
  });
  await showAdaptiveSheet<void>(
    context,
    builder: (sheet) {
      final platform = Theme.of(sheet).platform;
      // The route `showAdaptiveSheet` picked: a Mac dialog, else a wide
      // layout's dialog, else the bottom sheet.
      final dialog = platform == TargetPlatform.macOS || isWideLayout(sheet);
      final height = MediaQuery.sizeOf(sheet).height;
      // A messenger of its own: a snack bar stays over the sheet instead of
      // also appearing in the Scaffold behind the modal.
      return ScaffoldMessenger(
        child: SizedBox(
          height: dialog
              ? (height - 96).clamp(320, 640).toDouble()
              : height * .94,
          child: _PromptLibrarySheet(
            store: store,
            draft: draft,
            onInsert: onInsert,
            lock: lock,
          ),
        ),
      );
    },
  );
}

String _countBucket(int count) => switch (count) {
  0 => '0',
  <= 5 => '1-5',
  <= 20 => '6-20',
  _ => '20+',
};

/// The sheet's state: the query, its nested navigator and the App Lock
/// listener that closes it.
class _PromptLibrarySheet extends StatefulWidget {
  const _PromptLibrarySheet({
    required this.store,
    required this.draft,
    required this.onInsert,
    required this.lock,
  });

  final PromptLibraryStore store;
  final String draft;
  final ValueChanged<String> onInsert;
  final AppLockController? lock;

  @override
  State<_PromptLibrarySheet> createState() => _PromptLibrarySheetState();
}

class _PromptLibrarySheetState extends State<_PromptLibrarySheet> {
  final _navigator = GlobalKey<NavigatorState>();
  final _covered = ValueNotifier(false);
  var _query = '';

  @override
  void initState() {
    super.initState();
    widget.lock?.addListener(_lockChanged);
    if (widget.lock?.covered == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _lockChanged());
    }
  }

  @override
  void dispose() {
    widget.lock?.removeListener(_lockChanged);
    _covered.dispose();
    super.dispose();
  }

  void _lockChanged() {
    final covered = widget.lock?.covered ?? false;
    _covered.value = covered;
    if (covered && mounted) dismissRoute(context);
  }

  void _close() {
    if (mounted) dismissRoute(context);
  }

  void _openEditor({PromptRowModel? prompt}) {
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => _EditorPage(
            store: widget.store,
            prompt: prompt,
            initialTitle: prompt?.title ?? '',
            initialBody: prompt?.body ?? '',
            covered: _covered,
            onClose: () => navigator.maybePop(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => NavigatorPopHandler(
    onPopWithResult: (_) => _navigator.currentState?.maybePop(),
    child: Navigator(
      key: _navigator,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => PopScope(
          // The first page has nothing to go back to: leaving it closes the
          // whole sheet.
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _close();
          },
          child: AnimatedBuilder(
            animation: widget.store,
            builder: (context, _) {
              final rows = [
                for (final prompt in widget.store.prompts)
                  PromptRowModel(
                    id: prompt.id,
                    title: prompt.title,
                    body: prompt.body,
                    createdAt: prompt.createdAt,
                    updatedAt: prompt.updatedAt,
                  ),
              ];
              final draft = widget.draft;
              return PromptLibraryView(
                rows: rows,
                query: _query,
                onQueryChanged: (value) => setState(() => _query = value),
                onInsert: (row) {
                  widget.onInsert(row.body);
                  _close();
                },
                onRowAction: (row, action) => switch (action) {
                  PromptLibraryRowAction.edit => _openEditor(prompt: row),
                  PromptLibraryRowAction.delete => unawaited(
                    _confirmDelete(row),
                  ),
                },
                onAdd: () => _openEditor(),
                onSaveCurrent: draft.trim().isEmpty
                    ? null
                    : () => _openEditorForDraft(draft),
                onClearSearch: () => setState(() => _query = ''),
                onCancel: _close,
              );
            },
          ),
        ),
      ),
    ),
  );

  void _openEditorForDraft(String draft) {
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => _EditorPage(
            store: widget.store,
            initialTitle: SavedPrompt.autoTitle(draft),
            initialBody: draft,
            covered: _covered,
            onClose: () => navigator.maybePop(),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(PromptRowModel row) async {
    final l10n = context.l10n;
    final confirmed = await showDestructiveConfirm(
      context,
      title: l10n.chatPromptLibraryDeleteTitle,
      message: l10n.chatPromptLibraryDeleteMessage(row.title),
      confirmLabel: l10n.chatPromptLibraryDeleteConfirm,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
      dismissWhen: _covered,
    );
    if (!confirmed) return;
    final deleted = await widget.store.delete(row.id);
    if (!deleted && mounted) _showDeleteFailed(context);
  }
}

void _showDeleteFailed(BuildContext context) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(context.l10n.chatPromptLibraryDeleteFailed)),
  );
}

/// The editor's route: owns the save outcome wording, the busy flag and the
/// delete confirmation.
class _EditorPage extends StatefulWidget {
  const _EditorPage({
    required this.store,
    this.prompt,
    required this.initialTitle,
    required this.initialBody,
    required this.covered,
    required this.onClose,
  });

  final PromptLibraryStore store;
  final PromptRowModel? prompt;
  final String initialTitle;
  final String initialBody;
  final ValueNotifier<bool> covered;
  final VoidCallback onClose;

  @override
  State<_EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<_EditorPage> {
  var _busy = false;
  String? _titleError;
  String? _bodyError;
  String? _banner;

  Future<void> _save(String title, String body) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _titleError = null;
      _bodyError = null;
      _banner = null;
    });
    final prompt = widget.prompt;
    final result = prompt == null
        ? await widget.store.create(title: title, body: body)
        : await widget.store.update(prompt.id, title: title, body: body);
    if (!mounted) return;
    final l10n = context.l10n;
    switch (result) {
      case PromptSaveResult.saved:
        widget.onClose();
        return;
      case PromptSaveResult.titleEmpty:
        _titleError = l10n.chatPromptLibraryErrorTitleEmpty;
      case PromptSaveResult.bodyEmpty:
        _bodyError = l10n.chatPromptLibraryErrorBodyEmpty;
      case PromptSaveResult.titleTooLong:
        _titleError = l10n.chatPromptLibraryErrorTitleTooLong(
          kMaxPromptTitleLength,
        );
      case PromptSaveResult.bodyTooLong:
        _bodyError = l10n.chatPromptLibraryErrorBodyTooLong(
          kMaxPromptBodyLength,
        );
      case PromptSaveResult.full:
        _banner = l10n.chatPromptLibraryErrorFull;
      case PromptSaveResult.missing:
        _banner = l10n.chatPromptLibraryErrorMissing;
      case PromptSaveResult.notStored:
        _banner = l10n.chatPromptLibrarySaveFailed;
    }
    setState(() => _busy = false);
  }

  Future<void> _delete() async {
    final prompt = widget.prompt;
    if (prompt == null) return;
    final l10n = context.l10n;
    final confirmed = await showDestructiveConfirm(
      context,
      title: l10n.chatPromptLibraryDeleteTitle,
      message: l10n.chatPromptLibraryDeleteMessage(prompt.title),
      confirmLabel: l10n.chatPromptLibraryDeleteConfirm,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
      dismissWhen: widget.covered,
    );
    if (!confirmed) return;
    final deleted = await widget.store.delete(prompt.id);
    if (!mounted) return;
    if (!deleted) {
      _showDeleteFailed(context);
      return;
    }
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.prompt;
    return PromptLibraryEditor(
      initialTitle: widget.initialTitle,
      initialBody: widget.initialBody,
      createdAt: prompt?.createdAt,
      updatedAt: prompt?.updatedAt,
      titleError: _titleError,
      bodyError: _bodyError,
      banner: _banner,
      busy: _busy,
      onSave: (title, body) => unawaited(_save(title, body)),
      onDelete: prompt == null ? null : () => unawaited(_delete()),
    );
  }
}
