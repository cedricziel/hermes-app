import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_controller.dart';
import '../chat/widgets/thread_actions_menu.dart';
import '../chat/queue_storage/queue_broker.dart';
import '../chat/queue_storage/durable_queue_store.dart';
import '../chat/queue_storage/queue_record.dart';
import '../telemetry/breadcrumbs.dart';

import 'conversation_window_args.dart';
import 'window_auth_interceptor.dart';

/// The window command that toggles a conversation window's Activity
/// inspector, next to the [ThreadAction] names.
const kInspectorWindowCommand = 'inspector';

/// The window command that opens or closes a conversation window's Find in
/// Conversation, next to the [ThreadAction] names.
const kFindWindowCommand = 'find';

String? windowSessionOwnerKey(AuthController auth) {
  final server = auth.baseUrl;
  if (!auth.protectedRequestsAllowed || server == null) return null;
  final gated = auth.status?.authRequired ?? true;
  final owner = auth.verifiedOwner;
  if (gated && owner == null) return null;
  final scope = gated
      ? [
          'authenticated',
          owner!.server,
          owner.user,
          owner.organization,
          owner.provider,
        ]
      : ['anonymous', server];
  return sha256.convert(utf8.encode(jsonEncode(scope))).toString();
}

/// A chat on a profile; a session id is only unique within one.
typedef ConversationRef = ({String threadId, String? profile});

/// Answers a call a conversation window makes to the main window.
typedef ConversationWindowCallHandler = Future<Object?> Function(
  String method,
  Map<String, Object?> args,
);

/// The native side of conversation windows, as the main window sees it.
abstract interface class ConversationWindowHost {
  /// Opens a window for [args], starting with [draft] in its composer, and
  /// returns its id. The window shows itself once it has set up its frame.
  Future<String> create(
    ConversationWindowArgs args, {
    ConversationDraft? draft,
  });

  /// Starts the quick panel's engine for [launch] and returns its window id.
  /// The panel shows itself once its engine runs.
  Future<String> createPanel(QuickPanelLaunch launch);

  /// Shows the quick panel, or hides it while it is key; false when there
  /// is no panel to toggle.
  Future<bool> togglePanel();

  /// Brings the window to the front; throws for a window that is gone.
  Future<void> focus(String windowId);

  /// Sends a thread action, by name, to the window's own engine.
  Future<void> command(String windowId, String command);

  /// Closes the window natively, whether or not its engine is listening.
  Future<void> close(String windowId);

  /// Closes every conversation window natively.
  Future<void> closeAll();

  /// Brings the main window back, also after it was closed.
  Future<void> showMain();

  /// The ids of every window still open, each time one opens or closes.
  Stream<Set<String>> get liveWindows;

  /// Fires each time the main window becomes the key window.
  Stream<void> get mainFocused;

  void listen(ConversationWindowCallHandler handler);
}

/// One open conversation window.
class ConversationWindowEntry {
  const ConversationWindowEntry(
    this.windowId,
    this.args, {
    this.pinned = false,
    this.exportBusy = false,
  });

  final String windowId;
  final ConversationWindowArgs args;

  /// Whether the window's chat is pinned, as the window last reported.
  final bool pinned;

  /// Whether the window's own chat export runs, as it last reported.
  final bool exportBusy;
}

/// Keeps the open windows' arguments for the next launch.
class ConversationWindowStore {
  ConversationWindowStore(this._prefs);

  final SharedPreferencesAsync _prefs;
  static const _key = 'conversation_windows';
  Future<void> _writes = Future.value();

  Future<List<ConversationWindowArgs>> load() async {
    try {
      await _writes;
      final saved = await _prefs.getString(_key);
      if (saved == null) return const [];
      final rows = jsonDecode(saved);
      if (rows is! List) return const [];
      return [...rows.map(ConversationWindowArgs.fromJson).nonNulls];
    } on Object {
      return const [];
    }
  }

  Future<void> save(Iterable<ConversationWindowArgs> windows) {
    final encoded = jsonEncode([for (final window in windows) window.toJson()]);
    final saved = _writes.then((_) async {
      try {
        await _prefs.setString(_key, encoded);
      } on Object catch (error) {
        debugPrint('Could not save conversation windows: ${error.runtimeType}');
      }
    });
    _writes = saved;
    return saved;
  }
}

/// The conversation windows of the main window (macOS): which are open,
/// which is key, the calls they make to the main window, and the list that
/// is opened again on the next launch.
class ConversationWindows extends ChangeNotifier {
  ConversationWindows({
    required this._host,
    required this._store,
    required this._connection,
    required this._ownerKey,
    required this._headers,
    this.queueStore,
    this.queueAllowed,
    this._breadcrumbs = Breadcrumbs.none,
    this._events = noopAppEventLogger,
  }) {
    _host.listen(_handle);
    _subscriptions
      ..add(_host.liveWindows.listen(_retain))
      ..add(
        _host.mainFocused.listen((_) {
          if (!_disposed && _connection() != null && _ownerKey() != null) {
            _setKey(null);
            _mainFocused.add(null);
          }
        }),
      );
  }

  AuthController? _auth;
  VoidCallback? _authChanged;
  bool? _sessionUsable;
  bool _missingOwner = false;
  int? _ownerGeneration;
  bool _disposed = false;

  void bindSession(AuthController auth) {
    if (_disposed || (identical(_auth, auth) && _authChanged != null)) return;
    if (_authChanged case final listener?) _auth?.removeListener(listener);
    _auth = auth;
    _sessionUsable = null;
    _ownerGeneration = null;
    void changed() {
      final usable =
          auth.protectedRequestsAllowed &&
          auth.state == HermesConnectionState.ready &&
          _ownerKey() != null;
      final missingOwner =
          auth.protectedRequestsAllowed &&
          auth.state == HermesConnectionState.ready &&
          _ownerKey() == null;
      final wasMissing = _missingOwner;
      _missingOwner = missingOwner;
      final retired =
          _ownerGeneration != null && _ownerGeneration != auth.ownerGeneration;
      final wasUsable = _sessionUsable;
      _sessionUsable = usable;
      _ownerGeneration = auth.ownerGeneration;
      if (wasUsable == null ||
          retired ||
          (wasUsable == true && !usable) ||
          (missingOwner && !wasMissing)) {
        final restore = wasUsable == null
            ? !missingOwner
            : !retired && auth.sessionExpired && auth.expiredOwner != null;
        _breadcrumbs(
          wasUsable == null
              ? 'window.session.initialized'
              : 'window.session.suspended',
          {'restore': restore},
        );
        unawaited(
          closeAll(forget: !restore).catchError((Object _) {
            _breadcrumbs('window.session.close_failed');
          }),
        );
      }
      if (usable && (wasUsable != true || retired)) {
        _breadcrumbs('window.session.resumed');
        unawaited(restore());
      }
    }

    _authChanged = changed;
    auth.addListener(changed);
    changed();
  }

  final ConversationWindowHost _host;
  final ConversationWindowStore _store;
  final ({String baseUrl, bool authRequired})? Function() _connection;
  final WindowAuthHeaders _headers;
  final String? Function() _ownerKey;
  final Future<PromptQueueStore> Function()? queueStore;
  final bool Function()? queueAllowed;
  final _queueSalt = List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  var _queueEpoch = 0;
  Listenable? _queueChanges;
  void bindQueueAccess(Listenable changes) {
    _queueChanges?.removeListener(queueAccessChanged);
    _queueChanges = changes;
    changes.addListener(queueAccessChanged);
  }

  void queueAccessChanged() {
    if (_disposed) return;
    _queueEpoch++;
    final command = queueAllowed?.call() == true
        ? 'queue.unlocked'
        : 'queue.locked';
    for (final id in [
      ..._windows.map((window) => window.windowId),
      if (_panel != null) _panel!.id,
    ]) {
      unawaited(_host.command(id, command).catchError((Object _) {}));
    }
  }

  final Breadcrumbs _breadcrumbs;
  final AppEventLogger _events;
  final _subscriptions = <StreamSubscription<void>>[];
  final _mainFocused = StreamController<void>.broadcast();
  final _showInMain =
      StreamController<
        ({int generation, String? owner, ConversationRef ref})
      >.broadcast();
  final _panelTookVoice = StreamController<void>.broadcast();

  /// Fires when the quick panel starts recording, so the main window stops
  /// its own dictation.
  Stream<void> get panelTookVoice => _panelTookVoice.stream;

  /// Stops the quick panel's dictation, as the main window starts its own.
  Future<void> stopPanelDictation() async {
    if (_panel case final panel? when panel.presented) {
      await _host.command(panel.id, 'stopDictation');
    }
  }

  final _windows = <ConversationWindowEntry>[];
  List<ConversationWindowEntry> get windows => List.unmodifiable(_windows);

  /// The conversation window that is key; null while the main window is.
  String? get keyWindowId => _keyWindowId;
  String? _keyWindowId;

  /// Whether the quick panel is shown, and so key: the native panel is made
  /// key when shown and hides itself when it loses focus, except while it is
  /// held (then it stays up with no event until the hold ends). It reports
  /// shown and hidden, not key changes, so those stand for them.
  bool get quickPanelKey => _panelKey;
  bool _panelKey = false;

  void _setPanelKey(bool key) {
    if (_panelKey == key) return;
    _panelKey = key;
    notifyListeners();
  }

  final _touched = <ConversationRef>{};

  /// The conversation window that is key, or null while the main window is.
  ConversationWindowEntry? get keyWindow => _keyWindow;

  /// The open window of [threadId] on [profile], if there is one.
  ConversationWindowEntry? windowFor(String threadId, String? profile) {
    for (final window in _windows) {
      if (window.args.shows(threadId, profile)) return window;
    }
    return null;
  }

  /// The chats opened in a window this session, which the main window
  /// reloads when it becomes key again.
  List<ConversationRef> get touched => [..._touched];

  /// Fires each time the main window becomes key.
  Stream<void> get mainFocused => _mainFocused.stream;

  /// The chats a window asked the main window to select ("Show in Main
  /// Window").
  Stream<ConversationRef> get showInMainRequests => _showInMain.stream
      .where(
        (request) =>
            !_disposed &&
            request.generation == _generation &&
            request.owner == _ownerKey(),
      )
      .map((request) => request.ref);

  /// The main window's current profile, which the quick panel sends to;
  /// set by the shell that owns the profiles.
  String? Function()? currentProfile;

  /// The quick panel. It is kept apart from [windows]: it is neither saved
  /// nor listed.
  _QuickPanel? _panel;

  /// How long a new panel's engine has to start and show the panel before a
  /// press gives up on it and makes another.
  static const _panelStartup = Duration(seconds: 15);
  Future<bool>? _creatingPanel;

  bool _restored = false;

  /// Windows being created, whose ids are not known yet. A new window can ask
  /// for headers before its creation has returned.
  final _creating = <Future<void>>{};

  /// Bumped by [closeAll], so windows a restore is still opening for the old
  /// session are closed again.
  int _generation = 0;
  Future<void>? _closing;
  bool _nativeSafe = true;
  int _closeFailures = 0;

  Future<bool> _nativeReady() async {
    final closing = _closing;
    try {
      if (closing != null) await closing;
    } on Object {
      return false;
    }
    return !_disposed && _nativeSafe;
  }

  Future<void> _closeRetired(String windowId) async {
    try {
      await _host.close(windowId);
    } on Object {
      _closeFailures++;
      _nativeSafe = false;
      _breadcrumbs('window.session.close_failed');
    }
  }

  /// Opens [threadId] of [profile] in a window of its own, starting with
  /// [draft] in its composer, or brings its window to the front when it
  /// already has one. False when no window could be shown.
  Future<bool> open(
    String threadId, {
    required String? profile,
    required String title,
    ConversationDraft? draft,
  }) async {
    final connection = _connection();
    final owner = _ownerKey();
    if (_disposed || connection == null || owner == null) return false;
    final generation = _generation;
    if (!await _nativeReady() ||
        generation != _generation ||
        _ownerKey() != owner ||
        _connection()?.baseUrl != connection.baseUrl) {
      return false;
    }
    if (windowFor(threadId, profile) case final window?) {
      if (!_isCurrent(window.args)) return false;
      if (await focus(window.windowId)) return true;
    }
    if (_disposed ||
        !_nativeSafe ||
        generation != _generation ||
        _ownerKey() != owner ||
        _connection()?.baseUrl != connection.baseUrl) {
      return false;
    }
    return _create(
      ConversationWindowArgs(
        threadId: threadId,
        profile: profile,
        title: title,
        baseUrl: connection.baseUrl,
        authRequired: connection.authRequired,
        ownerKey: owner,
      ),
      draft: draft,
    );
  }

  Future<void>? _restoring;

  Future<void> restore() {
    final pending = _restoring;
    if (pending != null) return pending;
    if (_restored || _disposed) return Future.value();
    final restoring = _restore();
    _restoring = restoring;
    return restoring.whenComplete(() {
      if (identical(_restoring, restoring)) _restoring = null;
    });
  }

  Future<void> _restore() async {
    final owner = _ownerKey();
    if (!_nativeSafe && _closing == null) {
      try {
        await closeAll(forget: false);
      } on Object {
        return;
      }
    }
    final generation = _generation;
    if (!await _nativeReady() ||
        generation != _generation ||
        owner != _ownerKey()) {
      return;
    }
    final connection = _connection();
    if (connection == null) return;
    if (_ownerKey() == null) {
      await _store.save(const []);
      return;
    }
    _restored = true;
    final saved = await _store.load();
    if (_disposed || generation != _generation) return;
    final matching = saved.where(_isCurrent).toList();
    if (matching.length != saved.length) {
      final retained = <ConversationRef, ConversationWindowArgs>{
        for (final args in matching)
          (threadId: args.threadId, profile: args.profile): args,
        for (final entry in _windows)
          if (_isCurrent(entry.args))
            (threadId: entry.args.threadId, profile: entry.args.profile):
                entry.args,
      };
      await _store.save(retained.values);
    }
    for (final args in matching) {
      if (_disposed || generation != _generation || !_isCurrent(args)) return;
      if (windowFor(args.threadId, args.profile) != null) continue;
      await _create(args);
    }
  }

  bool _isCurrent(ConversationWindowArgs args) =>
      !_disposed &&
      _connection()?.baseUrl == args.baseUrl &&
      args.ownerKey != null &&
      args.ownerKey == _ownerKey();

  Future<bool> _create(
    ConversationWindowArgs args, {
    ConversationDraft? draft,
  }) async {
    final done = Completer<void>();
    _creating.add(done.future);
    try {
      return await _createWindow(args, draft);
    } finally {
      _creating.remove(done.future);
      done.complete();
    }
  }

  Future<bool> _createWindow(
    ConversationWindowArgs args,
    ConversationDraft? draft,
  ) async {
    final generation = _generation;
    final String windowId;
    try {
      windowId = await _host.create(args, draft: draft);
    } on Object catch (error) {
      debugPrint('Could not open a conversation window: ${error.runtimeType}');
      return false;
    }
    if (generation != _generation || !_isCurrent(args)) {
      await _closeRetired(windowId);
      return false;
    }
    _windows.add(ConversationWindowEntry(windowId, args));
    _breadcrumbs('window.opened', {'open': _windows.length});
    _touched.add((threadId: args.threadId, profile: args.profile));
    unawaited(_changed());
    return true;
  }

  /// Shows the quick panel, creating it on first use, or hides it while it
  /// is key. False without a connection.
  Future<bool> togglePanel() async {
    final generation = _generation;
    final owner = _ownerKey();
    final connection = _connection();
    if (_disposed || connection == null || owner == null) return false;
    if (!await _nativeReady() ||
        generation != _generation ||
        owner != _ownerKey()) {
      return false;
    }
    final creating = _creatingPanel;
    if (creating != null) return creating;
    if (_panel case final panel?) {
      // Until its engine reports in, natively there is no panel to toggle,
      // and the press must not start a second engine.
      if (!panel.presented) {
        if (clock.now().difference(panel.createdAt) < _panelStartup) {
          return true;
        }
        _panel = null;
        await _closeRetired(panel.id);
      } else if (await _host.togglePanel()) {
        return !_disposed &&
            generation == _generation &&
            owner == _ownerKey() &&
            identical(_panel, panel);
      }
    }
    if (_disposed ||
        !_nativeSafe ||
        generation != _generation ||
        owner != _ownerKey() ||
        connection.baseUrl != _connection()?.baseUrl) {
      return false;
    }
    final created = _createPanel(
      QuickPanelLaunch(
        baseUrl: connection.baseUrl,
        authRequired: connection.authRequired,
        ownerKey: owner,
      ),
    );
    _creatingPanel = created;
    try {
      return await created;
    } finally {
      if (identical(_creatingPanel, created)) _creatingPanel = null;
    }
  }

  Future<bool> _createPanel(QuickPanelLaunch launch) async {
    final generation = _generation;
    final owner = _ownerKey();
    final String windowId;
    try {
      windowId = await _host.createPanel(launch);
    } on Object catch (error) {
      debugPrint('Could not open the quick panel: ${error.runtimeType}');
      return false;
    }
    if (_disposed ||
        generation != _generation ||
        _connection()?.baseUrl != launch.baseUrl ||
        owner != _ownerKey()) {
      await _closeRetired(windowId);
      return false;
    }
    _panel = _QuickPanel(windowId, launch.baseUrl, owner!, clock.now());
    return true;
  }

  /// Brings [windowId] to the front. A window that went away without the
  /// main window hearing of it is dropped, and false is returned.
  Future<bool> focus(String windowId) async {
    final generation = _generation;
    final entry = _entry(windowId);
    if (!_nativeSafe || entry == null || !_isCurrent(entry.args)) return false;
    try {
      await _host.focus(windowId);
      return generation == _generation &&
          identical(_entry(windowId), entry) &&
          _isCurrent(entry.args);
    } on Object {
      if (generation == _generation && identical(_entry(windowId), entry)) {
        await _drop(windowId);
      }
      return false;
    }
  }

  Future<void> _drop(String windowId) =>
      _removeWhere((w) => w.windowId == windowId);

  Future<void> _removeWhere(bool Function(ConversationWindowEntry) test) async {
    final before = _windows.length;
    _windows.removeWhere(test);
    if (_keyWindow == null) _setKey(null);
    if (_windows.length != before) {
      _breadcrumbs('window.closed', {'open': _windows.length});
      await _changed();
    }
  }

  ConversationWindowEntry? _entry(Object? windowId) =>
      _windows.where((w) => w.windowId == windowId).firstOrNull;

  ConversationWindowEntry? get _keyWindow => _entry(_keyWindowId);

  Future<void> showMainWindow() => _host.showMain();

  /// Closes the key conversation window; false when the main window is key.
  Future<bool> closeKeyWindow() async {
    final key = _keyWindowId;
    if (key == null) return false;
    await _host.close(key);
    return true;
  }

  /// Runs [action] (pin, rename, copy, archive, delete) on the chat of the
  /// key conversation window; false when the main window is key.
  Future<bool> runInKeyWindow(ThreadAction action) =>
      _commandKeyWindow(action.name);

  /// Shows or hides the Activity inspector of the key conversation window;
  /// false when the main window is key.
  Future<bool> toggleKeyWindowInspector() =>
      _commandKeyWindow(kInspectorWindowCommand);

  /// Opens or closes Find in Conversation in the key conversation window;
  /// false when the main window is key.
  Future<bool> toggleKeyWindowFind() => _commandKeyWindow(kFindWindowCommand);

  Future<bool> _commandKeyWindow(String command) async {
    final key = _keyWindowId;
    if (key == null) return false;
    await _host.command(key, command);
    return true;
  }

  /// Closes every window. A sign-out or another server also forgets them;
  /// with [forget] off (the session expired) they open again once the user
  /// is signed in.
  Future<void> closeAll({bool forget = true}) {
    final generation = ++_generation;
    final pending = [..._creating, ?_creatingPanel];
    final previous = _closing;
    _nativeSafe = false;
    if (_windows.isNotEmpty) _breadcrumbs('window.closed', {'open': 0});
    _windows.clear();
    _panel = null;
    _setPanelKey(false);
    _creatingPanel = null;
    _touched.clear();
    _setKey(null);
    _restored = false;
    _restoring = null;
    if (forget) {
      unawaited(_changed());
    } else {
      notifyListeners();
    }
    final failures = _closeFailures;
    final nativeClose = previous == null
        ? _host.closeAll()
        : previous.catchError((Object _) {}).then((_) => _host.closeAll());
    final closing = Future.wait<Object?>([nativeClose, ...pending])
        .then<void>((_) {
          if (!_disposed &&
              generation == _generation &&
              failures == _closeFailures) {
            _nativeSafe = true;
          }
        });
    _closing = closing;
    unawaited(
      closing.then<void>(
        (_) {
          if (identical(_closing, closing)) _closing = null;
        },
        onError: (Object _, StackTrace _) {
          _closeFailures++;
          if (identical(_closing, closing)) _closing = null;
        },
      ),
    );
    return closing;
  }

  void _retain(Set<String> live) {
    if (!live.contains(_panel?.id)) {
      _panel = null;
      _setPanelKey(false);
    }
    unawaited(_removeWhere((w) => !live.contains(w.windowId)));
  }

  Future<Object?> _handle(String method, Map<String, Object?> args) async {
    final windowId = args['window_id'];
    if (_disposed) {
      return method == 'auth.headers' ? const <String, String>{} : null;
    }
    final generation = _generation;
    bool current() {
      if (_disposed || generation != _generation) return false;
      final entry = _entry(windowId);
      if (entry != null) return _isCurrent(entry.args);
      final panel = _panel;
      return panel != null &&
          windowId == panel.id &&
          panel.baseUrl == _connection()?.baseUrl &&
          panel.ownerKey == _ownerKey();
    }

    // A new engine can report in before `create` has returned.
    if ((method == 'focused' || method == 'panel') &&
        _entry(windowId) == null &&
        windowId != _panel?.id) {
      await Future.wait([..._creating, ?_creatingPanel]);
    }

    if (method != 'auth.headers' && method != 'closed' && !current()) {
      return method == 'panel.showInWindow' ? WindowMove.failed.name : null;
    }
    if (method.startsWith('queue.')) {
      final factory = queueStore;
      if (factory == null || queueAllowed?.call() != true || !current()) {
        return const {'ok': false, 'reason': 'unavailable'};
      }
      final operation = method.substring(6);
      final window = _entry(windowId);
      final panel = windowId == _panel?.id ? _panel : null;
      QueueScope? scope;
      if (window != null && window.args.ownerKey != null) {
        scope = QueueScope(
          serverKey: window.args.baseUrl,
          accountKey: window.args.ownerKey!,
          profile: window.args.profile,
          conversationId: window.args.threadId,
        );
      } else if (panel != null) {
        if (operation == 'lease') {
          final requested = args['scope'];
          if (requested is! Map ||
              requested['server'] != panel.baseUrl ||
              requested['account'] != panel.ownerKey ||
              requested['profile'] != currentProfile?.call() ||
              requested['conversation'] is! String ||
              (requested['conversation'] as String).isEmpty) {
            return const {'ok': false, 'reason': 'unavailable'};
          }
          final ref = (
            threadId: requested['conversation'] as String,
            profile: requested['profile'] as String?,
          );
          if (panel.queueRef != ref) {
            panel.queueRef = ref;
            panel.queueGeneration++;
          }
        }
        if (panel.queueRef case final ref?) {
          scope = QueueScope(
            serverKey: panel.baseUrl,
            accountKey: panel.ownerKey,
            profile: ref.profile,
            conversationId: ref.threadId,
          );
        }
      }
      if (scope == null) return const {'ok': false, 'reason': 'unavailable'};
      final epoch = _queueEpoch;
      final panelGeneration = panel?.queueGeneration;
      final captured = scope;
      return QueueOperationBroker(
        scope: captured,
        lease:
            '$_queueSalt.$generation.$epoch.$windowId.${panelGeneration ?? 0}',
        store: factory,
        valid: () =>
            current() &&
            queueAllowed?.call() == true &&
            epoch == _queueEpoch &&
            (panel == null ||
                panelGeneration == panel.queueGeneration &&
                    panel.queueRef?.profile == currentProfile?.call()),
      ).handle(operation, args);
    }
    switch (method) {
      case 'auth.headers':
        // Only a window of the server signed in to gets its credentials.
        if (_entry(windowId) == null && windowId != _panel?.id) {
          await Future.wait([..._creating, ?_creatingPanel]);
        }
        final baseUrl = windowId == _panel?.id
            ? _panel?.baseUrl
            : _entry(windowId)?.args.baseUrl;
        if (baseUrl == null || !current()) {
          if (windowId is String) {
            unawaited(_drop(windowId));
            unawaited(_closeRetired(windowId));
          }
          return const <String, String>{};
        }
        final rejected = args['rejected'];
        final headers = await _headers(
          rejected: rejected is Map ? rejected.cast<String, String>() : null,
        );
        return current() ? headers : const <String, String>{};
      case 'focused':
        if (args['focused'] == true) {
          _setKey(windowId as String?);
        } else if (windowId == _keyWindowId) {
          _setKey(null);
        }
      case 'title':
        final title = args['title'];
        final pinned = args['pinned'] == true;
        final index = _windows.indexWhere((w) => w.windowId == windowId);
        if (index < 0 || title is! String) return null;
        final window = _windows[index];
        if (window.args.title == title && window.pinned == pinned) return null;
        _windows[index] = ConversationWindowEntry(
          window.windowId,
          window.args.withTitle(title),
          pinned: pinned,
          exportBusy: window.exportBusy,
        );
        if (window.args.title == title) {
          notifyListeners();
        } else {
          unawaited(_changed());
        }
      case 'exportBusy':
        final busy = args['busy'] == true;
        final index = _windows.indexWhere((w) => w.windowId == windowId);
        if (index < 0 || _windows[index].exportBusy == busy) return null;
        final window = _windows[index];
        _windows[index] = ConversationWindowEntry(
          window.windowId,
          window.args,
          pinned: window.pinned,
          exportBusy: busy,
        );
        notifyListeners();
      case 'showInMain':
        final threadId = args['thread_id'];
        if (threadId is String) {
          _showInMain.add((
            generation: generation,
            owner: _ownerKey(),
            ref: (threadId: threadId, profile: args['profile'] as String?),
          ));
        }
        await _host.showMain();
      case 'showMain':
        await _host.showMain();
      case 'profile.current':
        return currentProfile?.call();
      case 'panel':
        if (args['event'] == 'shown' && windowId == _panel?.id) {
          _panel?.presented = true;
        }
        if (windowId == _panel?.id) {
          switch (args['event']) {
            case 'shown':
              _setPanelKey(true);
            case 'hidden':
              _setPanelKey(false);
          }
        }
        _recordPanel(args['event'], args['reason'], args['continued']);
      case 'panel.showInWindow':
        // The panel has hidden itself; its chat goes on in a window.
        final threadId = args['thread_id'];
        final title = args['title'];
        if (windowId != _panel?.id || threadId is! String) {
          return WindowMove.failed.name;
        }
        _events('panel.opened_in_window');
        final profile = args['profile'] as String?;
        final existed = windowFor(threadId, profile) != null;
        final shown = await open(
          threadId,
          profile: profile,
          title: title is String ? title : '',
          draft: switch (ConversationDraft.fromJson(args['draft'])) {
            final draft? when !draft.isEmpty => draft,
            _ => null,
          },
        );
        if (!shown) return WindowMove.failed.name;
        return (existed ? WindowMove.focused : WindowMove.opened).name;
      case 'panel.dictating':
        if (windowId == _panel?.id) _panelTookVoice.add(null);
      case 'closed':
        // The native side waits for this before the app may quit.
        if (windowId is String) await _drop(windowId);
    }
    return null;
  }

  static const _hideReasons = {
    'escape',
    'shortcut',
    'focus_lost',
    'open_in_hermes',
  };

  /// Crumbs for what the panel reports, with only fixed values.
  void _recordPanel(Object? event, Object? reason, Object? continued) {
    switch (event) {
      case 'chat':
        _breadcrumbs('panel.chat', {'continued': continued == true});
      case 'shown':
        _breadcrumbs('panel.shown');
      case 'hidden':
        _breadcrumbs('panel.hidden', {
          'reason': _hideReasons.contains(reason) ? reason! : 'other',
        });
    }
  }

  void _setKey(String? windowId) {
    if (_keyWindowId == windowId) return;
    _keyWindowId = windowId;
    _breadcrumbs('window.key', {'conversation': windowId != null});
    notifyListeners();
  }

  Future<void> _changed() {
    final saved = _store.save(_windows.map((w) => w.args));
    notifyListeners();
    return saved;
  }

  @override
  void dispose() {
    _queueChanges?.removeListener(queueAccessChanged);
    _disposed = true;
    _generation++;
    if (_authChanged case final listener?) _auth?.removeListener(listener);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _mainFocused.close();
    _showInMain.close();
    _panelTookVoice.close();
    super.dispose();
  }
}

/// The quick panel's window and the server it was started for.
class _QuickPanel {
  _QuickPanel(this.id, this.baseUrl, this.ownerKey, this.createdAt);

  final String id;
  final String baseUrl;
  final DateTime createdAt;
  final String ownerKey;

  /// Whether its engine has started and shown the panel.
  bool presented = false;
  ConversationRef? queueRef;
  var queueGeneration = 0;
}
