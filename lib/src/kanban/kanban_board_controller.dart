import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_channel/stream_channel.dart';

import '../telemetry/report_bug.dart';
import 'kanban_models.dart';
import 'kanban_repository.dart';

/// Opens the plugin's event stream for [board], resuming after event [since].
typedef KanbanEventsConnect = Future<StreamChannel<String>> Function({
  required int since,
  String? board,
});

/// The state of the Kanban board screen: the loaded board, its filters, and
/// the live event stream that keeps it current.
///
/// An event only says that the board changed, so each burst of events causes
/// one refetch. The stream resumes after the newest event the snapshot
/// includes, so nothing is missed across a reconnect.
class KanbanBoardController extends ChangeNotifier {
  KanbanBoardController({
    required this.repository,
    required this.connect,
    this.debounce = const Duration(milliseconds: 300),
    this.reconnectDelay = _defaultReconnectDelay,
    this.prefs,
    this.prefsKey = 'hermes.kanban.board',
    this.log = noopAppEventLogger,
    this.activity,
  }) {
    activity?.addListener(_activityChanged);
  }

  /// Whether protected board work may run; omission allows activity.
  final ValueListenable<bool>? activity;

  /// Where the chosen board is remembered between launches; null forgets it.
  final SharedPreferencesAsync? prefs;

  /// The preference the chosen board is kept under; callers scope it to the
  /// server, since board slugs repeat across servers.
  final String prefsKey;

  final KanbanRepository repository;
  final KanbanEventsConnect connect;
  final Duration debounce;
  final Duration Function(int attempt) reconnectDelay;

  /// Where reconnects of the event stream are logged.
  final AppEventLogger log;

  static Duration _defaultReconnectDelay(int attempt) =>
      Duration(seconds: math.min(30, 1 << math.min(attempt, 5)));

  KanbanBoard? _board;
  List<KanbanBoardInfo> _boards = const [];
  Object? _error;
  bool _loading = false;
  bool _live = false;
  bool _active = true;
  bool _disposed = false;

  bool get _canWork => !_disposed && (activity?.value ?? true);

  bool _current(int generation) => _canWork && generation == _generation;

  void _activityChanged() {
    if (_disposed) return;
    // Nested delivery can hide the false value; every notification retires work.
    final generation = ++_generation;
    _loading = false;
    _live = false;
    _cursor = 0;
    unawaited(_stopStream());
    notifyListeners();
    if (_current(generation)) unawaited(start());
  }

  void _requireCurrent(int generation) {
    if (!_current(generation)) throw StateError('Kanban activity suspended');
  }

  Future<T> _mutate<T>(int generation, Future<T> Function() run) async {
    _requireCurrent(generation);
    try {
      final result = await run();
      _requireCurrent(generation);
      return result;
    } on Object {
      _requireCurrent(generation);
      rethrow;
    }
  }

  String? _boardSlug;
  String? _tenant;
  String? _assignee;
  String _query = '';
  bool _includeArchived = false;

  final _selected = <String>{};

  String _status = 'running';

  /// Tasks the last refetch found in a different column than before, so the
  /// board can show them arriving. Empty after a first load.
  Set<String> _arrived = const {};

  int _generation = 0;

  /// Counts board fetches. A board is applied unless a newer one already
  /// was; a failure only when it is the newest fetch.
  int _fetches = 0;
  int _appliedFetch = 0;

  /// Counts board-list reads, so a slower, older answer cannot replace a
  /// newer list.
  int _boardListFetches = 0;
  int _cursor = 0;
  // ignore: cancel_subscriptions
  StreamSubscription<String>? _events;
  StreamChannel<String>? _channel;
  Timer? _refreshTimer;
  Timer? _reconnectTimer;

  KanbanBoard? get board => _board;
  List<KanbanBoardInfo> get boards => _boards;

  /// Whether [boards] came from a read that succeeded; an empty list from a
  /// failed first read does not say which slugs are free.
  bool get boardsKnown => _boardsKnown;
  bool _boardsKnown = false;

  /// Slugs a create has submitted and that the loaded list does not show yet.
  /// A second create must not post one of them, even while the list is stale
  /// or a reload after a successful create failed.
  final _submittedSlugs = <String>{};
  Set<String> get submittedSlugs => Set.unmodifiable(_submittedSlugs);

  /// Counts started board creates across both screens, so an older create's
  /// answer cannot take over a newer submission.
  int _boardCreateGeneration = 0;

  /// Starts a create for [slug] and returns its order. The slug stays
  /// reserved until a loaded list shows it.
  int beginBoardCreate(String slug) {
    _submittedSlugs.add(slug);
    _boardCreateGeneration++;
    if (!_disposed) notifyListeners();
    return _boardCreateGeneration;
  }

  /// Whether [generation] is still the newest create that was started.
  bool isLatestBoardCreate(int generation) =>
      generation == _boardCreateGeneration;

  /// Frees [slug] again when the plugin itself refused the create. A lost or
  /// 5xx answer keeps it, because the create may have been applied.
  void releaseBoardSlug(String slug) {
    if (_disposed) return;
    if (_submittedSlugs.remove(slug)) notifyListeners();
  }

  /// The selected board's entry in the board list, with its workspace
  /// defaults; null while the list has not loaded or does not know it.
  KanbanBoardInfo? get boardInfo =>
      _boards.where((b) => b.slug == _boardSlug).firstOrNull;
  Object? get error => _error;
  bool get loading => _loading;

  /// Whether the event stream is connected.
  bool get live => _live;

  /// Whether the board is on screen. The event stream is closed while it is
  /// not, and reopened after the last event seen when it is again, so the
  /// events missed meanwhile arrive then.
  bool get active => _active;

  set active(bool value) {
    if (_active == value || _disposed) return;
    _active = value;
    if (!value) {
      unawaited(_stopStream(keepRefetch: true));
      _setLive(false);
    } else if (_board != null && _events == null) {
      unawaited(_listen());
    }
  }

  String? get boardSlug => _boardSlug;

  /// Counts the user's own board picks (`selectBoard`), so a create that
  /// started earlier can tell whether a pick has happened since. Falling back
  /// to another board after a list read is not a pick.
  int get selectionGeneration => _selectionGeneration;
  int _selectionGeneration = 0;
  String? get tenant => _tenant;
  String? get assignee => _assignee;
  String get query => _query;
  bool get includeArchived => _includeArchived;

  /// Counts every change of board or filter (never a status chip switch), so
  /// a view can tell that something changed even when the change was undone
  /// while the board was still loading.
  int get filterGeneration => _filterGeneration;
  int _filterGeneration = 0;

  /// Every change of the board or of a filter goes through here, so none can
  /// forget to count.
  void _scopeChanged(void Function() change) {
    change();
    _filterGeneration++;
  }

  /// The last refetch failed while a board is held, so what is shown may be
  /// stale. Without a board the full-page error covers the failure instead.
  bool get refreshFailed => _board != null && _error != null;

  /// The plugin answered 404: it was switched off after the app saw it on.
  bool get unavailable =>
      _error is DioException &&
      (_error as DioException).response?.statusCode == 404;

  /// The board's columns after the search and assignee filter.
  List<KanbanColumn> get columns {
    final board = _board;
    if (board == null) return const [];
    final needle = _query.trim().toLowerCase();
    bool keep(KanbanTask t) =>
        (_assignee == null || t.assignee == _assignee) &&
        (needle.isEmpty ||
            t.title.toLowerCase().contains(needle) ||
            t.id.toLowerCase().contains(needle) ||
            (t.body?.toLowerCase().contains(needle) ?? false));
    return [
      for (final c in board.columns)
        KanbanColumn(name: c.name, tasks: c.tasks.where(keep).toList()),
    ];
  }

  /// The column a narrow screen lists: the one picked last, or the first
  /// column while the board lacks it.
  String get shownStatus {
    final columns = this.columns;
    if (columns.isEmpty || columns.any((c) => c.name == _status)) {
      return _status;
    }
    return columns.first.name;
  }

  void showStatus(String status) {
    _status = status;
    notifyListeners();
  }

  /// Moves [task] to [status], showing it there before the server answers.
  /// [reason] is the note for blocking it, [result] the note for completing it.
  /// Throws what the server refused; the caller refreshes either way.
  /// Rejects with [StateError] if authenticated activity is suspended.
  Future<void> moveTask(
    KanbanTask task,
    String status, {
    String? reason,
    String? result,
  }) async {
    final generation = _generation;
    _requireCurrent(generation);
    if (task.status == status) return;
    previewMove(task.id, status);
    await _mutate(
      generation,
      () => repository.updateTask(
        task.id,
        status: status,
        blockReason: reason == null || reason.isEmpty ? null : reason,
        result: result == null || result.isEmpty ? null : result,
        board: _boardSlug,
      ),
    );
  }

  /// Applies one change to every selected task and returns the ones it could
  /// not apply to. Selection ends when all went through; otherwise only the
  /// refused tasks stay selected, so the change can be retried on them.
  /// Rejects with [StateError] if authenticated activity is suspended.
  Future<List<KanbanBulkFailure>> bulkUpdate({
    String? status,
    String? assignee,
    int? priority,
    String? effort,
    bool clearEffort = false,
    bool archive = false,
  }) async {
    final generation = _generation;
    _requireCurrent(generation);
    final ids = _selected.toList();
    if (ids.isEmpty) return const [];
    final failures = await _mutate(
      generation,
      () => repository.bulkUpdate(
        ids,
        status: status,
        assignee: assignee,
        priority: priority,
        effort: effort,
        clearEffort: clearEffort,
        archive: archive,
        board: _boardSlug,
      ),
    );
    if (failures.isEmpty) {
      stopSelecting();
    } else {
      // A refusal without a task id cannot say which to keep, so keep all.
      final failed = failures.map((f) => f.id).where((id) => id.isNotEmpty);
      if (failed.isNotEmpty) keepSelected(failed);
    }
    _requireCurrent(generation);
    unawaited(refresh());
    return failures;
  }

  /// Runs the dispatcher now instead of waiting for its next tick.
  /// Rejects with [StateError] if authenticated activity is suspended.
  Future<void> dispatch() =>
      _mutate(_generation, () => repository.dispatch(board: _boardSlug));

  /// Whether the last refetch moved [id] here from another column, or added
  /// it.
  bool arrived(String id) => _arrived.contains(id);

  /// Ids picked for a bulk change; empty outside selection mode.
  Set<String> get selected => Set.unmodifiable(_selected);

  bool isSelected(String id) => _selected.contains(id);
  bool get selecting => _selecting;
  bool _selecting = false;

  void startSelecting([String? first]) {
    _selecting = true;
    if (first != null) _selected.add(first);
    notifyListeners();
  }

  void toggleSelected(String id) {
    if (!_selected.remove(id)) _selected.add(id);
    notifyListeners();
  }

  /// Keeps only [ids] selected, so a change that failed for some tasks can
  /// be retried on exactly those.
  void keepSelected(Iterable<String> ids) {
    _selected.retainAll(ids.toSet());
    notifyListeners();
  }

  void stopSelecting() {
    _selecting = false;
    _selected.clear();
    notifyListeners();
  }

  Future<void> start() async {
    final generation = _generation;
    if (!_current(generation)) return;
    await loadBoards();
    if (!_current(generation)) return;
    await refresh();
  }

  /// Reads the board list; on the first read, opens the board chosen last
  /// time, else the one the server has current.
  Future<void> loadBoards() {
    final read = _loadBoards();
    _boardListRead = read;
    unawaited(
      read.whenComplete(() {
        if (identical(_boardListRead, read)) _boardListRead = null;
        _boardListReads++;
      }),
    );
    return read;
  }

  /// Counts finished board-list reads, successful or not. A test can wait for
  /// a read it superseded to return without polling the clock.
  int get boardListReads => _boardListReads;
  int _boardListReads = 0;

  Future<void>? _boardListRead;

  /// Waits until no board-list read is in flight, including one that starts
  /// while an earlier read is awaited, so a form that is about to ask for a
  /// name validates against the latest answer.
  Future<void> get boardsSettled async {
    var read = _boardListRead;
    while (read != null) {
      await read;
      read = _boardListRead;
    }
  }

  /// Whether a board-list read is in flight. A view waits on [boardsSettled]
  /// rather than polling.
  bool get readingBoards => _boardListRead != null;

  /// Whether [slug] belongs to a known board, including `default`, which the
  /// plugin always has.
  bool boardSlugTaken(String slug) =>
      slug == 'default' ||
      _boards.any((b) => b.slug == slug) ||
      _submittedSlugs.contains(slug);

  Future<void> _loadBoards() async {
    if (!_canWork) return;
    // Two reads can overlap (opening the manager, then a create's reload); a
    // slower, older answer must not replace a newer list. A board pick during
    // the read does not make the list stale: it only decides which board to
    // open.
    final fetch = ++_boardListFetches;
    bool newest() => _canWork && fetch == _boardListFetches;
    try {
      final boards = await repository.listBoards();
      if (!newest()) return;
      _boards = boards;
      _boardsKnown = true;
      // The list now vouches for these; a create's reservation survives only
      // until its board shows up here.
      _submittedSlugs.removeWhere((s) => boards.any((b) => b.slug == s));
      if (_boardSlug == null) {
        final saved = await prefs?.getString(prefsKey);
        // A board picked while the preference was loading wins over it.
        if (!newest() || _boardSlug != null) return;
        _scopeChanged(
          () => _boardSlug =
              boards.where((b) => b.slug == saved).firstOrNull?.slug ??
              boards.where((b) => b.isCurrent).firstOrNull?.slug,
        );
        // The board on screen came from the server's default while no slug
        // was known; follow the slug now chosen so writes hit what is shown.
        if (_board != null) await _restart();
      } else if (!boards.any((b) => b.slug == _boardSlug)) {
        _scopeChanged(() {
          _boardSlug = boards.where((b) => b.isCurrent).firstOrNull?.slug;
          _tenant = null;
          _assignee = null;
        });
        await _restart();
      }
      if (newest()) notifyListeners();
    } on Object catch (e, stack) {
      if (!newest()) return;
      // The cached rows stay for display, but they no longer vouch for a name:
      // the next create retries the read before it accepts one.
      _boardsKnown = false;
      // The switcher is optional; the board still loads without it.
      reportBug(e, stack, 'the Kanban board list');
    }
  }

  /// Fetches the board now and (re)starts the event stream from it.
  Future<void> refresh() async {
    if (!_canWork) return;
    var generation = _generation;
    final fetch = ++_fetches;
    bool newest() => _current(generation) && fetch == _fetches;
    var applied = false;
    _loading = _board == null;
    notifyListeners();
    if (!_current(generation)) return;
    try {
      final board = await repository.loadBoard(
        board: _boardSlug,
        tenant: _tenant,
        includeArchived: _includeArchived,
      );
      if (!_current(generation) || fetch < _appliedFetch) return;
      _appliedFetch = fetch;
      applied = true;
      _arrived = _movedSince(_board, board);
      _board = board;
      _error = null;
      final ids = {
        for (final c in board.columns)
          for (final t in c.tasks) t.id,
      };
      _selected.retainAll(ids);
      _cursor = math.max(_cursor, board.latestEventId);
      if (_active && _events == null) unawaited(_listen());
    } on Object catch (e) {
      if (!newest()) return;
      applied = true;
      _error = e;
      if (unavailable) {
        _dropBoard();
        // Dropping supersedes in-flight stream work; this refresh still owns
        // the state it reports below.
        generation = _generation;
      }
    } finally {
      if (_current(generation) && (applied || fetch == _fetches)) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  static Set<String> _movedSince(KanbanBoard? before, KanbanBoard after) {
    if (before == null) return const {};
    final was = {
      for (final c in before.columns)
        for (final t in c.tasks) t.id: c.name,
    };
    return {
      for (final c in after.columns)
        for (final t in c.tasks)
          if (was[t.id] != c.name) t.id,
    };
  }

  /// Shows [id] in the [status] column now, before the server has answered,
  /// so a dropped card does not snap back while the request runs. The refetch
  /// that follows every move puts back whatever the server decided.
  void previewMove(String id, String status) {
    if (!_canWork) return;
    final board = _board;
    if (board == null || !board.columns.any((c) => c.name == status)) return;
    final task = board.columns
        .expand((c) => c.tasks)
        .where((t) => t.id == id)
        .firstOrNull;
    if (task == null) return;
    _board = KanbanBoard(
      columns: [
        for (final c in board.columns)
          KanbanColumn(
            name: c.name,
            tasks: [
              for (final t in c.tasks)
                if (t.id != id) t,
              if (c.name == status) task.withStatus(status),
            ],
          ),
      ],
      tenants: board.tenants,
      assignees: board.assignees,
      latestEventId: board.latestEventId,
    );
    notifyListeners();
  }

  /// The plugin is gone, so what the board showed is no longer true and the
  /// stream has nothing to deliver.
  void _dropBoard() {
    _generation++;
    unawaited(_stopStream());
    _live = false;
    _board = null;
    _arrived = const {};
  }

  /// Stops the timers and closes the event stream. The synchronous part runs
  /// before the first await, so callers need not wait for it. [keepRefetch]
  /// lets a refetch already due run, since the cursor is past its events.
  Future<void> _stopStream({bool keepRefetch = false}) async {
    if (!keepRefetch) {
      _refreshTimer?.cancel();
      _refreshTimer = null;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final events = _events;
    _events = null;
    _closeChannel();
    await events?.cancel();
  }

  void _scheduleRefresh(int generation) {
    if (!_current(generation)) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(debounce, () {
      if (_current(generation)) unawaited(refresh());
    });
  }

  Future<void> _listen({int attempt = 0}) async {
    final generation = _generation;
    if (!_current(generation) || !_active) return;
    _reconnectTimer?.cancel();
    StreamChannel<String>? listeningChannel;
    void retry() {
      if (!_current(generation) ||
          !_active ||
          !identical(_channel, listeningChannel)) {
        return;
      }
      _events = null;
      _closeChannel();
      _setLive(false);
      if (!_current(generation) || !_active) return;
      final delay = reconnectDelay(attempt);
      log('kanban.events.reconnect', {
        'attempt': attempt + 1,
        'delay_ms': delay.inMilliseconds,
      });
      if (!_current(generation) || !_active) return;
      _reconnectTimer = Timer(delay, () {
        if (_current(generation) && _active) {
          unawaited(_listen(attempt: attempt + 1));
        }
      });
    }

    try {
      final channel = await connect(since: _cursor, board: _boardSlug);
      listeningChannel = channel;
      // Superseded, or another listener won the race for the stream.
      if (!_current(generation) || !_active || _events != null) {
        unawaited(channel.sink.close());
        return;
      }
      _channel = channel;
      _setLive(true);
      if (!_current(generation) || !_active || !identical(_channel, channel)) {
        unawaited(channel.sink.close());
        return;
      }
      final events = channel.stream.listen(
        (frame) {
          if (!_current(generation) ||
              !_active ||
              !identical(_channel, channel)) {
            return;
          }
          attempt = 0;
          if (_absorb(frame)) _scheduleRefresh(generation);
        },
        onError: (_) => retry(),
        onDone: retry,
        cancelOnError: true,
      );
      if (!_current(generation) ||
          !_active ||
          !identical(_channel, channel) ||
          _events != null) {
        unawaited(events.cancel());
        unawaited(channel.sink.close());
        return;
      }
      _events = events;
    } on Object catch (e, stack) {
      // The connect throws a StateError when the page has no session token,
      // so every failure is retried; only a real bug is also reported.
      reportBug(e, stack, 'the Kanban event stream');
      retry();
    }
  }

  /// Advances the cursor; whether the frame carried any events.
  bool _absorb(String frame) {
    try {
      final data = jsonDecode(frame);
      if (data is! Map) return false;
      final cursor = data['cursor'];
      if (cursor is num) _cursor = math.max(_cursor, cursor.toInt());
      final events = data['events'];
      return events is List && events.isNotEmpty;
    } on FormatException {
      return false;
    }
  }

  /// Closes the socket itself; cancelling the subscription alone leaves it
  /// open.
  void _closeChannel() {
    final channel = _channel;
    _channel = null;
    if (channel != null) unawaited(channel.sink.close());
  }

  void _setLive(bool live) {
    if (_live == live || _disposed) return;
    _live = live;
    notifyListeners();
  }

  Future<void> _restart() async {
    if (!_canWork) return;
    final generation = ++_generation;
    await _stopStream();
    // A newer restart began while this one waited; it owns the rest.
    if (!_current(generation)) return;
    _live = false;
    _cursor = 0;
    _selected.clear();
    _selecting = false;
    _board = null;
    _arrived = const {};
    _error = null;
    await refresh();
  }

  Future<void> selectBoard(String slug) async {
    if (!_canWork) return;
    // A create that started earlier reads this to tell whether the user has
    // picked a board since; a list fallback below is not a pick.
    _selectionGeneration++;
    // Filters belong to the board they were set on; a tenant the new board
    // lacks would hide its tasks with no way to clear it.
    _scopeChanged(() {
      _boardSlug = slug;
      _tenant = null;
      _assignee = null;
    });
    await Future.wait([_restart(), _rememberBoard(slug)]);
  }

  /// A preference that cannot be written only means the choice is forgotten
  /// on the next launch; it must not stop the board from opening.
  Future<void> _rememberBoard(String slug) async {
    try {
      await prefs?.setString(prefsKey, slug);
    } on Object catch (_) {}
  }

  Future<void> setTenant(String? tenant) {
    if (!_canWork) return Future<void>.value();
    _scopeChanged(() => _tenant = tenant);
    return _restart();
  }

  Future<void> setIncludeArchived(bool value) {
    if (!_canWork) return Future<void>.value();
    _scopeChanged(() => _includeArchived = value);
    return _restart();
  }

  void setAssignee(String? assignee) {
    _scopeChanged(() => _assignee = assignee);
    notifyListeners();
  }

  void setQuery(String query) {
    _scopeChanged(() => _query = query);
    notifyListeners();
  }

  @override
  void dispose() {
    activity?.removeListener(_activityChanged);
    _disposed = true;
    unawaited(_stopStream());
    super.dispose();
  }
}
