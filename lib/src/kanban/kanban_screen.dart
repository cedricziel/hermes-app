import 'dart:async';

import 'package:hermes_app/src/widgets/adaptive_popup_menu_button.dart';
import 'package:hermes_app/src/widgets/state_message.dart';

import 'package:hermes_app/src/theme/breakpoints.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_otel/flutter_otel.dart' show noopAppEventLogger;
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../api/hermes_repositories.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_controller.dart';
import '../chat/widgets/new_chat_fab.dart';
import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_sources.dart';
import '../macos/mac_commands.dart';
import '../navigation/keyboard_shortcuts.dart';
import '../navigation/desktop_navigation_history.dart';
import '../macos/mac_toolbar.dart';
import '../theme/platform_chrome.dart';
import '../shell/shell_navigation.dart';
import '../theme/app_icons.dart';
import '../theme/hermes_theme.dart';
import '../widgets/named_icon_button.dart';
import '../widgets/platform_refresh.dart';
import 'kanban_board_controller.dart';
import 'kanban_boards_screen.dart';
import 'kanban_clipboard.dart';
import 'kanban_create_screen.dart';
import 'kanban_errors.dart';
import 'kanban_events_connection.dart';
import 'kanban_files.dart';
import 'kanban_inspector.dart';
import 'kanban_models.dart';
import 'kanban_palette_source.dart';
import 'kanban_repository.dart';
import 'kanban_workers_screen.dart';
import 'widgets/kanban_board_menu.dart';
import 'widgets/kanban_board_toolbar.dart';
import 'widgets/kanban_bulk_bar.dart';
import 'widgets/kanban_card.dart';
import 'widgets/kanban_card_drag.dart';
import 'widgets/kanban_card_menu.dart';
import 'widgets/kanban_drop_strip.dart';
import 'widgets/kanban_inspector_layout.dart';
import 'widgets/kanban_mac_toolbar.dart';
import 'widgets/kanban_new_board_dialog.dart';
import 'widgets/kanban_status_chips.dart';
import 'kanban_orchestration_dialog.dart';
import 'widgets/kanban_quick_add.dart';
import 'widgets/kanban_task_choice_dialog.dart';
import 'widgets/kanban_task_model_picker.dart';
import 'widgets/kanban_task_panel.dart';
import 'widgets/new_task_fab.dart';

/// The Kanban board: status chips over a card list on a phone, real columns
/// on a wide screen. Kept current by the plugin's event stream.
class KanbanScreen extends StatefulWidget {
  const KanbanScreen({
    super.key,
    this.repository,
    this.connect,
    this.files = const PlatformKanbanFiles(),
  });

  /// The file dialogs used to attach and save attachments.
  final KanbanFiles files;

  /// Override the repository / event stream built from the signed-in client.
  final KanbanRepository? repository;
  final KanbanEventsConnect? connect;

  @override
  State<KanbanScreen> createState() => _KanbanScreenState();
}

class _KanbanScreenState extends State<KanbanScreen> {
  late final KanbanBoardController _controller;

  /// Saved phone list offsets; owned here so a rebuilt shell starts at the top.
  /// Replaced whenever the board or a filter changes, so only a status chip
  /// switch ever brings an offset back.
  var _offsets = PageStorageBucket();
  int _offsetsGeneration = 0;
  late final KanbanRepository _repository;
  late final AppLifecycleListener _lifecycle;

  /// The task a Mac window shows beside the board.
  final _inspector = KanbanInspector();

  /// The board the screen last saw, so a transition the controller makes
  /// (falling back after a list read) closes the inspector's task too.
  String? _boardSlug;

  /// Whether the shell shows this page, and whether the app is on screen; the
  /// event stream runs only while both hold.
  bool _visible = true;
  bool _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);

  /// The card a phone is dragging by its handle, while it is.
  String? _dragId;

  ContentPaletteSource? _paletteSourceValue;

  ContentPaletteSource get _paletteSource =>
      _paletteSourceValue ??= kanbanPaletteSource(
        board: () => _controller.board,
        // A failed first read is settled, not still loading.
        loaded: () =>
            _controller.board != null ||
            (_controller.error != null && !_controller.loading),
        changes: _controller,
        open: _open,
        loadingHint: _paletteLoadingHint,
      );

  String _paletteLoadingHint() =>
      mounted ? context.l10n.commandPaletteContentLoading : '';

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthController>();
    final repositories = widget.repository == null || widget.connect == null
        ? HermesRepositories.of(context)
        : null;
    _repository = widget.repository ?? repositories!.kanban;
    KanbanEventsConnect connect;
    if (widget.connect != null) {
      connect = widget.connect!;
    } else {
      connect = hermesKanbanEventsConnect(
        baseUrl: auth.baseUrl!,
        authRequired: auth.status?.authRequired ?? true,
        api: repositories!.api,
        telemetry: repositories.telemetry.kanban(),
      );
    }
    _controller = KanbanBoardController(
      repository: _repository,
      connect: connect,
      prefs: SharedPreferencesAsync(),
      prefsKey: 'hermes.kanban.board.${auth.baseUrl}',
      log: repositories?.telemetry.events ?? noopAppEventLogger,
    )..start();
    _boardSlug = _controller.boardSlug;
    _controller.addListener(_boardChanged);
    unawaited(_inspector.load());
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = _isForeground(state);
        _syncActive();
      },
    );
  }

  /// A desktop window that only lost focus is still on screen.
  static bool _isForeground(AppLifecycleState? state) =>
      state != AppLifecycleState.hidden &&
      state != AppLifecycleState.paused &&
      state != AppLifecycleState.detached;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = Visibility.of(context);
    _syncActive();
  }

  void _syncActive() => _controller.active = _visible && _foreground;

  @override
  void dispose() {
    _controller.removeListener(_boardChanged);
    _inspector.dispose();
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The inspector's task belongs to the board that is leaving, however the
  /// board changed: a pick, a create, or the controller's fallback after a
  /// list read.
  void _boardChanged() {
    if (_controller.boardSlug == _boardSlug) return;
    _boardSlug = _controller.boardSlug;
    _inspector.close();
  }

  bool get _mac => platformChromeOf(context) == PlatformChrome.macos;

  /// Adds a task, or null while there is no board to add to or tasks are
  /// being selected.
  VoidCallback? get _newTask =>
      _controller.board == null || _controller.selecting ? null : _create;

  /// Whether the New task button floats over the board (every platform but
  /// the Mac, which has a toolbar button), so lists end clear of it.
  bool get _fabShown => !_mac && _newTask != null;

  /// The same room the chat list leaves under its button (the extended
  /// button is the same 56 points tall), plus the bottom inset the button sits
  /// above: an explicit list padding replaces the safe area a null one adds.
  double get _fabInset => _fabShown
      ? NewChatFab.listBottomPadding + MediaQuery.paddingOf(context).bottom
      : 0;

  bool _reloading = false;

  /// The lanes a person may add a card to: the ones the app may set, minus
  /// the dispatcher's Scheduled and Running and the workflow's Review, which
  /// the desktop board also locks.
  static const _lockedAddStatuses = {
    'scheduled',
    'running',
    'review',
    'archived',
  };

  bool _canAddTo(String status) =>
      kanbanSettableStatuses.contains(status) &&
      !_lockedAddStatuses.contains(status) &&
      !_controller.selecting;

  /// The board's tasks, as choices for the new task's parent.
  List<KanbanParentOption> get _parentOptions => [
    for (final task
        in _controller.board?.columns.expand((c) => c.tasks) ??
            const <KanbanTask>[])
      KanbanParentOption(id: task.id, title: task.title),
  ];

  /// A reload the user asked for, from the toolbar or View > Reload.
  Future<void> _reload() async {
    setState(() => _reloading = true);
    try {
      await _controller.refresh();
    } finally {
      if (mounted) setState(() => _reloading = false);
    }
  }

  /// What File > New and View > Inspector do while the board is in front.
  Map<MacCommand, MacCommandHandler> _menuCommands() => {
    MacCommand.newChat: MacCommandHandler(
      _newTask,
      title: context.l10n.macosMenuNewTask,
    ),
    if (_mac || bindsDesktopChords(Theme.of(context).platform))
      MacCommand.reload: MacCommandHandler(
        _reloading ? null : () => unawaited(_reload()),
      ),
    if (_mac)
      MacCommand.toggleInspector: MacCommandHandler(
        _inspector.toggle,
        title: _inspector.shown
            ? context.l10n.chatActivityInspectorHide
            : context.l10n.chatActivityInspectorShow,
      ),
  };

  Future<void> _selectBoard(String slug) async {
    // The inspector's task belongs to the board that is leaving.
    _inspector.close();
    await _controller.selectBoard(slug);
  }

  void _manageBoards() {
    // The list is read once at start; opening the page retries it, so a board
    // the plugin has that a failed read missed shows up here.
    unawaited(_controller.loadBoards());
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KanbanBoardsScreen(
          controller: _controller,
          repository: _repository,
        ),
      ),
    );
  }

  /// Names a new board, creates it and opens it, so the form's result is the
  /// board itself rather than a row in a list two taps away.
  Future<void> _newBoard() async {
    if (!await _boardNamesKnown()) return;
    if (!mounted || !_inFront) return;
    final name = await showKanbanNewBoardDialog(
      context,
      takenSlugs: () => {
        'default',
        for (final b in _controller.boards) b.slug,
        ..._controller.submittedSlugs,
      },
      slugsChanged: _controller,
    );
    if (name == null || !mounted) return;
    final slug = kanbanBoardSlugFor(name);
    // Only the latest create across both screens and the latest explicit pick
    // may take over; the list fallback after a failed first read is not a pick.
    final selections = _controller.selectionGeneration;
    final created = await runKanbanBoardCreate(
      context,
      repository: _repository,
      controller: _controller,
      slug: slug,
      name: name,
    );
    if (!created.ok || !mounted) return;
    await _controller.loadBoards();
    if (!mounted ||
        !_controller.isLatestBoardCreate(created.create) ||
        _controller.selectionGeneration != selections) {
      return;
    }
    await _selectBoard(slug);
  }

  /// Whether this page is the one in front: on screen, in the foreground and
  /// not under a pushed route.
  bool get _inFront {
    if (!mounted || !_visible || !_foreground) return false;
    final route = ModalRoute.of(context);
    return route == null || route.isCurrent;
  }

  /// The form refuses a name only when it knows the boards; without a
  /// successful list read it cannot tell whether a slug is free, so nothing is
  /// opened and the user is asked to try again.
  Future<bool> _boardNamesKnown() async {
    // A refresh already under way decides which names are free; wait for it.
    await _controller.boardsSettled;
    if (_controller.boardsKnown) return true;
    await _controller.loadBoards();
    // A newer read may have started while this retry ran; wait for the
    // authoritative answer before accepting a name.
    await _controller.boardsSettled;
    if (!mounted || !_inFront) return false;
    if (_controller.boardsKnown) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.kanbanBoardsCheckFailed)),
    );
    return false;
  }

  PreferredSizeWidget _macToolbar() => KanbanMacToolbar(
    taskCount: _controller.columns.fold(0, (n, c) => n + c.tasks.length),
    boards: _controller.boards,
    board: _controller.boardSlug,
    profiles: _controller.board?.assignees ?? const [],
    profile: _controller.assignee,
    live: _controller.live,
    inspectorShown: _inspector.shown,
    onNewTask: _newTask,
    onSelectBoard: _selectBoard,
    onNewBoard: _newBoard,
    onManageBoards: _manageBoards,
    onProfileChanged: _controller.setAssignee,
    onToggleInspector: _inspector.toggle,
    onRefresh: () => unawaited(_reload()),
    refreshing: _reloading,
    more: _controller.board == null
        ? null
        : MacToolbarMenu<String>(
            label: context.l10n.kanbanMenuMore,
            icon: AppIcons.more,
            onSelected: _onMore,
            itemBuilder: _moreItems,
          ),
  );

  @override
  Widget build(BuildContext context) {
    return ProvidesPaletteSource(
      source: _paletteSource,
      child: ListenableBuilder(
        listenable: Listenable.merge([_controller, _inspector]),
        builder: (context, _) => Scaffold(
          appBar: _controller.selecting
              ? AppBar(
                  leading: ShellMenu.clearOfWindowControls(
                    context,
                    NamedIconButton(
                      label: context.l10n.kanbanSelectionCancel,
                      icon: AppIcons.close,
                      onPressed: _controller.stopSelecting,
                    ),
                  ),
                  title: Text(
                    context.l10n.kanbanSelectionCount(
                      _controller.selected.length,
                    ),
                  ),
                )
              : _mac
              ? _macToolbar()
              : AppBar(
                  leading: ShellMenu.button(context),
                  title: Text(context.l10n.kanbanTitle),
                  actions: [
                    KanbanBoardMenu(
                      boards: _controller.boards,
                      selected: _controller.boardSlug,
                      onSelected: _selectBoard,
                      onNewBoard: _newBoard,
                      onManage: _manageBoards,
                    ),
                    KanbanLiveDot(live: _controller.live),
                    if (_controller.board != null) _moreMenu(),
                    const SizedBox(width: 4),
                  ],
                ),
          bottomNavigationBar: _controller.selecting
              ? KanbanBulkBar(
                  selectedCount: _controller.selected.length,
                  assignees: _controller.board?.assignees ?? const [],
                  onMove: (status) => unawaited(_bulk(status: status)),
                  onAssign: (assignee) => unawaited(_bulk(assignee: assignee)),
                  onPriority: (priority) =>
                      unawaited(_bulk(priority: priority)),
                  onEffort: (effort) => unawaited(
                    effort.isEmpty
                        ? _bulk(clearEffort: true)
                        : _bulk(effort: effort),
                  ),
                  onArchive: () => unawaited(_bulk(archive: true)),
                )
              : null,
          body: MacCommandScope(
            commands: _menuCommands(),
            child: _mac
                ? KanbanInspectorLayout(
                    board: _body(context),
                    shown: _inspector.shown,
                    inspector: _inspectorPanel(),
                  )
                : _body(context),
          ),
          floatingActionButton: !_fabShown
              ? null
              : NewTaskFab(onPressed: _newTask),
        ),
      ),
    );
  }

  Future<void> _create({String? status}) async {
    final boardInfo = _controller.boardInfo;
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => KanbanCreateScreen(
          repository: _repository,
          board: _controller.boardSlug,
          tenant: _controller.tenant,
          initialStatus: status,
          parentOptions: _parentOptions,
          defaultWorkspaceKind:
              boardInfo?.defaultWorkspaceKind ?? kanbanDefaultWorkspaceKind,
          defaultWorkdir: boardInfo?.defaultWorkdir,
        ),
      ),
    );
    if (created == true) unawaited(_controller.refresh());
  }

  /// Creates a title-only card in [status] from the quick add row. The plugin
  /// creates Triage or Ready, so the card is moved afterwards when needed.
  Future<bool> _quickAdd(String status, String title) async {
    final l10n = context.l10n;
    String? moveError;
    final ok = await runKanbanAction(context, () async {
      final result = await _repository.createTask(
        title: title,
        tenant: _controller.tenant,
        triage: status == 'triage',
        board: _controller.boardSlug,
        workspaceKind:
            _controller.boardInfo?.defaultWorkspaceKind ??
            kanbanDefaultWorkspaceKind,
      );
      final id = result.taskId;
      if (id != null && result.status != null && result.status != status) {
        try {
          await _repository.updateTask(
            id,
            status: status,
            board: _controller.boardSlug,
          );
        } on KanbanException catch (e) {
          moveError = e.message;
        } on Object {
          // The card exists; only the move is unconfirmed, so the row clears
          // rather than inviting a second create.
          moveError = l10n.kanbanSomethingWentWrong;
        }
      }
    });
    if (!mounted) return false;
    if (moveError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(moveError!)));
    }
    if (ok) unawaited(_controller.refresh());
    return ok;
  }

  Widget? _inspectorPanel() {
    final taskId = _inspector.taskId;
    if (taskId == null) return null;
    return KanbanTaskPanel(
      key: ValueKey((_controller.boardSlug, taskId, _inspector.revision)),
      repository: _repository,
      files: widget.files,
      taskId: taskId,
      board: _controller.boardSlug,
      onChanged: _controller.refresh,
      onClose: _inspector.close,
      topPadding: 16,
    );
  }

  void _open(KanbanTask task) => _mac
      ? _inspector.open(task.id)
      : showKanbanTask(
          context,
          repository: _repository,
          files: widget.files,
          taskId: task.id,
          board: _controller.boardSlug,
          onChanged: _controller.refresh,
        );

  /// What a card's context menu asks for.
  Future<void> _cardAction(KanbanTask task, KanbanCardAction action) async {
    switch (action) {
      case KanbanCardAction.open:
        _open(task);
      case KanbanCardAction.select:
        _controller.startSelecting(task.id);
      case KanbanCardAction.moveTo:
        await _pickStatus(task);
      case KanbanCardAction.assign:
        await _assign(task);
      case KanbanCardAction.priority:
        await _prioritise(task);
      case KanbanCardAction.model:
        await _editModel(task);
      case KanbanCardAction.complete:
        await _moveWithNote(task, 'done');
      case KanbanCardAction.block:
        await _moveWithNote(task, 'blocked');
      case KanbanCardAction.archive:
        await _confirmThen(
          task,
          context.l10n.kanbanTaskArchiveTitle,
          context.l10n.kanbanArchive,
          () => _repository.archiveTask(task.id, board: _controller.boardSlug),
        );
      case KanbanCardAction.delete:
        await _confirmThen(
          task,
          context.l10n.kanbanTaskDeleteTitle,
          context.l10n.kanbanDelete,
          () => _repository.deleteTask(task.id, board: _controller.boardSlug),
        );
      case KanbanCardAction.copyId:
        await _copyId(task);
    }
  }

  /// Sends a change that went through to the board, which rereads it, and to
  /// the Mac inspector when it shows the same task.
  Future<void> _write(KanbanTask task, Future<void> Function() action) async {
    if (!await runKanbanAction(context, action)) return;
    if (!mounted) return;
    if (_inspector.taskId == task.id) _inspector.reload();
    unawaited(_controller.refresh());
  }

  Future<void> _confirmThen(
    KanbanTask task,
    String title,
    String confirm,
    Future<void> Function() action,
  ) async {
    if (!await confirmKanban(context, title: title, confirm: confirm) ||
        !mounted) {
      return;
    }
    if (!await runKanbanAction(context, action) || !mounted) return;
    if (_inspector.taskId == task.id) _inspector.close();
    unawaited(_controller.refresh());
  }

  Future<void> _pickStatus(KanbanTask task) async {
    final status = await showKanbanDialog<String>(
      context,
      builder: (dialog) => KanbanTaskChoiceDialog<String>(
        title: dialog.l10n.kanbanTaskMoveTo,
        options: [
          for (final s in kanbanSettableStatuses)
            if (s != task.status) s,
        ],
        selected: null,
        labelOf: (s) => kanbanStatusLabel(dialog.l10n, s),
        // Cancel, not the header's Done: Move to has a status named Done.
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(dialog.l10n.widgetsCancel),
          ),
        ],
        onPicked: (value) => Navigator.pop(dialog, value),
      ),
    );
    if (status == null || !mounted) return;
    await _moveWithNote(task, status);
  }

  Future<void> _assign(KanbanTask task) async {
    final names = _controller.board?.assignees ?? const <String>[];
    final picked = await showKanbanDialog<String>(
      context,
      builder: (dialog) => KanbanTaskChoiceDialog<String>(
        title: dialog.l10n.kanbanBulkAssignTitle,
        options: ['', ...names],
        selected: task.assignee ?? '',
        labelOf: (name) => name.isEmpty ? dialog.l10n.kanbanBulkNobody : name,
        onPicked: (value) => Navigator.pop(dialog, value),
      ),
    );
    if (picked == null || picked == (task.assignee ?? '') || !mounted) return;
    await _write(
      task,
      () => _repository.updateTask(
        task.id,
        assignee: picked,
        board: _controller.boardSlug,
      ),
    );
  }

  Future<void> _prioritise(KanbanTask task) async {
    final picked = await showKanbanDialog<int>(
      context,
      builder: (dialog) => KanbanTaskChoiceDialog<int>(
        title: dialog.l10n.kanbanBulkPriorityTitle,
        options: const [0, 1, 2, 3],
        selected: task.priority,
        labelOf: (priority) => priority == 0
            ? dialog.l10n.kanbanBulkPriorityNormal
            : dialog.l10n.kanbanTaskPriorityLevel(priority),
        onPicked: (value) => Navigator.pop(dialog, value),
      ),
    );
    if (picked == null || picked == task.priority || !mounted) return;
    await _write(
      task,
      () => _repository.updateTask(
        task.id,
        priority: picked,
        board: _controller.boardSlug,
      ),
    );
  }

  Future<void> _editModel(KanbanTask task) => pickKanbanTaskModel(
    context,
    task: task,
    loadOptions: _repository.loadModelOptions,
    onChoice: (choice) => _write(
      task,
      () => choice == null
          ? _repository.updateTask(
              task.id,
              clearModel: true,
              clearEffort: true,
              board: _controller.boardSlug,
            )
          : _repository.updateTask(
              task.id,
              model: choice,
              board: _controller.boardSlug,
            ),
    ),
    onName: (name) => _write(
      task,
      () => name.isEmpty
          ? _repository.updateTask(
              task.id,
              clearModel: true,
              board: _controller.boardSlug,
            )
          : _repository.updateTask(
              task.id,
              modelName: name,
              board: _controller.boardSlug,
            ),
    ),
  );

  Future<void> _copyId(KanbanTask task) => copyKanbanTaskId(context, task.id);

  /// Moves the task, asking for the note Blocked and Done take first.
  Future<void> _moveWithNote(KanbanTask task, String status) async {
    String? reason;
    String? result;
    if (status == 'blocked') {
      reason = await askKanbanText(
        context,
        title: context.l10n.kanbanTaskBlockedTitle,
        hint: context.l10n.kanbanTaskOptional,
        confirm: context.l10n.kanbanTaskBlock,
      );
      if (reason == null) return;
    } else if (status == 'done') {
      result = await askKanbanText(
        context,
        title: context.l10n.kanbanTaskResult,
        hint: context.l10n.kanbanTaskResultHint,
        confirm: context.l10n.kanbanTaskComplete,
        multiline: true,
      );
      if (result == null) return;
    }
    if (!mounted) return;
    await _move(task, status, reason: reason, result: result);
  }

  Future<void> _move(
    KanbanTask task,
    String status, {
    String? reason,
    String? result,
  }) async {
    setState(() => _dragId = null);
    if (task.status == status) return;
    final ok = await runKanbanAction(
      context,
      () => _controller.moveTask(task, status, reason: reason, result: result),
    );
    if (!mounted) return;
    if (ok && _inspector.taskId == task.id) _inspector.reload();
    unawaited(_controller.refresh());
  }

  Widget _moreMenu() => AdaptivePopupMenuButton<String>(
    onSelected: _onMore,
    itemBuilder: _moreItems,
  );

  List<PopupMenuEntry<String>> _moreItems(BuildContext context) {
    final l10n = context.l10n;
    return [
      PopupMenuItem(value: 'select', child: Text(l10n.kanbanMenuSelect)),
      PopupMenuItem(value: 'dispatch', child: Text(l10n.kanbanMenuDispatch)),
      PopupMenuItem(value: 'workers', child: Text(l10n.kanbanMenuWorkers)),
      PopupMenuItem(
        value: 'orchestration',
        child: Text(l10n.kanbanMenuOrchestration),
      ),
    ];
  }

  void _onMore(String value) {
    switch (value) {
      case 'select':
        _controller.startSelecting();
      case 'dispatch':
        _dispatch();
      case 'workers':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: RouteSettings(
              arguments: WorkersNavigationTarget(
                boardSlug: _controller.boardSlug,
              ),
            ),
            builder: (_) => KanbanWorkersScreen(
              repository: _repository,
              board: _controller.boardSlug,
              onChanged: _controller.refresh,
            ),
          ),
        );
      case 'orchestration':
        showKanbanOrchestrationDialog(
          context,
          repository: _repository,
          board: _controller.boardSlug,
        );
    }
  }

  Future<void> _dispatch() async {
    final ok = await runKanbanAction(context, _controller.dispatch);
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.kanbanMenuDispatched)));
    unawaited(_controller.refresh());
  }

  /// Applies one change to every selected task, reporting the ones it could
  /// not apply to.
  Future<void> _bulk({
    String? status,
    String? assignee,
    int? priority,
    String? effort,
    bool clearEffort = false,
    bool archive = false,
  }) async {
    final count = _controller.selected.length;
    if (count == 0) return;
    var failures = const <KanbanBulkFailure>[];
    final ok = await runKanbanAction(context, () async {
      failures = await _controller.bulkUpdate(
        status: status,
        assignee: assignee,
        priority: priority,
        effort: effort,
        clearEffort: clearEffort,
        archive: archive,
      );
    });
    if (!ok || !mounted || failures.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l10n.kanbanBulkFailed(
            failures.length,
            count,
            failures.first.error,
          ),
        ),
      ),
    );
  }

  Widget _card(KanbanTask task, {bool handleDrag = false}) {
    final selecting = _controller.selecting;
    return KanbanCardMenu(
      task: task,
      selecting: selecting,
      onAction: (action) => unawaited(_cardAction(task, action)),
      child: KanbanCard(
        task: task,
        selected: selecting
            ? _controller.isSelected(task.id)
            : _mac && _inspector.shown && _inspector.taskId == task.id,
        onTap: selecting
            ? () => _controller.toggleSelected(task.id)
            : () => _open(task),
        handle: handleDrag && !selecting
            ? KanbanDragHandle(
                task: task,
                onDragStarted: () => setState(() => _dragId = task.id),
                onDragEnd: () => setState(() => _dragId = null),
              )
            : null,
      ),
    );
  }

  /// A card in a list or a column. Its key follows the task, so a card that
  /// a refetch moved here is a new widget and can arrive with an animation.
  /// Every board but the Mac's shows the handle, since the long press opens the
  /// card's menu there; a mouse or trackpad still drags the card at once.
  Widget _item(KanbanTask task, {required bool narrow}) {
    final handle = platformChromeOf(context) != PlatformChrome.macos;
    return KanbanArrival(
      key: ValueKey(task.id),
      animate: _controller.arrived(task.id),
      child: narrow
          ? _card(task, handleDrag: true)
          : KanbanDraggableCard(
              task: task,
              child: _card(task, handleDrag: handle),
            ),
    );
  }

  Widget _body(BuildContext context) {
    final board = _controller.board;
    if (board == null) {
      if (_controller.loading) {
        return const Center(child: CircularProgressIndicator.adaptive());
      }
      return StateMessage(
        icon: _controller.unavailable ? AppIcons.extensionOff : AppIcons.error,
        title: _controller.unavailable
            ? context.l10n.kanbanUnavailableTitle
            : context.l10n.kanbanBoardLoadFailed,
        detail: _controller.unavailable
            ? context.l10n.kanbanUnavailableDetail
            : null,
        action: _controller.unavailable
            ? null
            : FilledButton(
                onPressed: _controller.refresh,
                child: Text(context.l10n.commonRetry),
              ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = _mac || constraints.maxWidth >= kKanbanColumnsBreakpoint;
        return Column(
          children: [
            if (_controller.refreshFailed)
              KanbanRefreshFailedNotice(onRetry: _controller.refresh),
            KanbanBoardToolbar(
              assignees: _mac ? const [] : board.assignees,
              tenants: board.tenants,
              assignee: _controller.assignee,
              tenant: _controller.tenant,
              includeArchived: _controller.includeArchived,
              wide: wide,
              onQueryChanged: _controller.setQuery,
              onAssigneeChanged: _controller.setAssignee,
              onTenantChanged: _controller.setTenant,
              onIncludeArchivedChanged: _controller.setIncludeArchived,
              onRefresh: _controller.refresh,
            ),
            Expanded(child: wide ? _columns(context) : _list(context)),
          ],
        );
      },
    );
  }

  Widget _list(BuildContext context) {
    final columns = _controller.columns;
    final shown = _controller.shownStatus;
    final tasks =
        columns.where((c) => c.name == shown).firstOrNull?.tasks ?? const [];
    if (_controller.filterGeneration != _offsetsGeneration) {
      _offsetsGeneration = _controller.filterGeneration;
      _offsets = PageStorageBucket();
    }
    final scope = '$_offsetsGeneration\u0000$shown';
    final addable = _canAddTo(shown);
    return PageStorage(
      bucket: _offsets,
      child: Column(
        children: [
          KanbanStatusChips(
            columns: columns,
            selected: shown,
            onSelected: _controller.showStatus,
          ),
          Expanded(
            child: Stack(
              children: [
                PlatformRefresh(
                  onRefresh: _controller.refresh,
                  child: ListView(
                    // One saved offset per status chip.
                    key: PageStorageKey<String>(scope),
                    padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + _fabInset),
                    children: [
                      if (tasks.isEmpty) ...[
                        const SizedBox(height: 80),
                        Center(child: Text(context.l10n.kanbanEmptyColumn)),
                      ] else
                        for (final (i, task) in tasks.indexed) ...[
                          if (i > 0) const SizedBox(height: 10),
                          _item(task, narrow: true),
                        ],
                      if (addable)
                        KanbanQuickAdd(
                          key: Key('kanban-quick-add-$shown'),
                          hint: context.l10n.kanbanQuickAddHint,
                          onSubmit: (title) => _quickAdd(shown, title),
                        ),
                    ],
                  ),
                ),
                if (tasks.any((t) => t.id == _dragId))
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: KanbanDropStrip(onDrop: _move),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _columns(BuildContext context) {
    final columns = _controller.columns;
    final mac = _mac;
    return ListView.separated(
      key: const Key('kanban-columns'),
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.all(mac ? 16 : 12),
      itemCount: columns.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, i) {
        final column = columns[i];
        final droppable = kanbanSettableStatuses.contains(column.name);
        final addable = _canAddTo(column.name);
        return SizedBox(
          width: mac ? 232 : 260,
          child: DragTarget<KanbanTask>(
            onWillAcceptWithDetails: (d) =>
                droppable && d.data.status != column.name,
            onAcceptWithDetails: (d) => _move(d.data, column.name),
            builder: (context, candidates, _) => DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kHermesRadius),
                color: candidates.isEmpty
                    ? null
                    : Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, left: 4),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${kanbanStatusLabel(context.l10n, column.name)}  '
                            '${column.tasks.length}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                        if (addable) ...[
                          const Spacer(),
                          NamedIconButton(
                            key: Key('kanban-add-${column.name}'),
                            label: context.l10n.kanbanQuickAddTo(
                              kanbanStatusLabel(context.l10n, column.name),
                            ),
                            icon: AppIcons.add,
                            onPressed: () => _create(status: column.name),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: _fabShown
                          ? EdgeInsets.only(bottom: _fabInset)
                          : null,
                      itemCount: column.tasks.length + (addable ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, j) => j == column.tasks.length
                          ? KanbanQuickAdd(
                              key: Key('kanban-quick-add-${column.name}'),
                              hint: context.l10n.kanbanQuickAddHint,
                              onSubmit: (title) =>
                                  _quickAdd(column.name, title),
                            )
                          : _item(column.tasks[j], narrow: false),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
