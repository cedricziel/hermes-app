import 'dart:async';

import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;

import '../report_chat_bug.dart';
import 'draft_scope.dart';
import 'draft_store.dart';

/// Waits out typing before the screen stores a draft, and never lets a clear
/// run ahead of a save: every write and delete goes through one chain.
///
/// The composer is never blocked: a failed write is recorded and thrown no
/// further, so the text stays in the field and the next change tries again.
/// Where a write lands, and whether the scope still belongs to the session,
/// is the persistence object's decision, not this one's.
class DraftAutosave {
  DraftAutosave({
    required this.write,
    required this.forget,
    this.debounce = const Duration(milliseconds: 400),
    this.events = noopAppEventLogger,
  });

  final Future<void> Function(DraftScope scope, String text) write;
  final Future<void> Function(DraftScope scope) forget;
  final Duration debounce;
  final AppEventLogger events;

  Timer? _timer;
  DraftScope? _pendingScope;
  String? _pendingText;
  DraftScope? _lastScope;
  String? _lastText;
  Future<void> _chain = Future.value();
  var _closed = false;

  /// The composer's text for [scope] changed. Empty text forgets the draft;
  /// text longer than a draft may hold is not stored, and the last draft that
  /// fit stays.
  void changed(DraftScope? scope, String text) {
    if (_closed || scope == null) return;
    if (_pendingScope == scope && _pendingText == text) return;
    if (_lastScope == scope && _lastText == text) return;
    if (text.isEmpty) {
      unawaited(clear(scope));
      return;
    }
    if (!draftFits(text)) return;
    _pendingScope = scope;
    _pendingText = text;
    _timer?.cancel();
    _timer = Timer(debounce, _flushPending);
  }

  /// Writes what is waiting now, e.g. when the chat is left or the app goes to
  /// the background.
  Future<void> flush() {
    _flushPending();
    return _chain;
  }

  /// Drops what is waiting without writing it, e.g. on sign-out. A write
  /// already in the chain still runs; a later [changed] starts again.
  void cancel() {
    _timer?.cancel();
    _timer = null;
    _pendingScope = null;
    _pendingText = null;
  }

  /// No write starts after this, and what waited is dropped. A flush already
  /// enqueued still lands.
  void close() {
    _closed = true;
    cancel();
  }

  /// Forgets [scope]'s draft, after any write already queued for it.
  Future<void> clear(DraftScope? scope) {
    if (scope == null) return _chain;
    if (_pendingScope == scope) {
      _timer?.cancel();
      _timer = null;
      _pendingScope = null;
      _pendingText = null;
    }
    if (_lastScope == scope) {
      _lastScope = null;
      _lastText = null;
    }
    return _enqueue('delete', scope);
  }

  /// Completes when everything queued so far has finished. Tests use it.
  Future<void> settle() => _chain;

  void _flushPending() {
    _timer?.cancel();
    _timer = null;
    final scope = _pendingScope;
    final text = _pendingText;
    _pendingScope = null;
    _pendingText = null;
    if (scope == null || text == null) return;
    _lastScope = scope;
    _lastText = text;
    unawaited(_enqueue('write', scope, text));
  }

  Future<void> _enqueue(String operation, DraftScope scope, [String? text]) {
    final done = _chain.then((_) async {
      try {
        if (text == null) {
          await forget(scope);
        } else {
          await write(scope, text);
        }
      } on Object catch (error, stack) {
        reportChatBug(error, stack, 'saving a chat draft');
        try {
          events('chat.draft.storage_failed', {
            'operation': operation,
            'reason': 'unavailable',
            'error.type': error.runtimeType.toString(),
          });
        } on Object {
          // Optional telemetry must never affect saving.
        }
      }
    });
    _chain = done;
    return done;
  }
}
