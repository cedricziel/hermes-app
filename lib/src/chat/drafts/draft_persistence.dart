import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;

import '../../app_lock/app_lock_controller.dart';
import '../../auth/auth_controller.dart';
import '../../windows/conversation_windows.dart' show windowSessionOwnerKey;
import '../report_chat_bug.dart';
import 'draft_scope.dart';
import 'draft_store.dart';
import 'durable_draft_store.dart';

/// The stored composer drafts, and the connection they belong to.
///
/// Reads are only allowed while the app is unlocked, the session is ready and
/// the window owner is known. An explicit sign-out deletes the account's
/// drafts (or the whole server, when its address is already gone) after any
/// write that had started; a session expiry only notifies, since the drafts
/// stay scoped to the owner they were typed under.
class DraftPersistence extends ChangeNotifier {
  DraftPersistence({
    required this.auth,
    required this.lock,
    Future<DraftStore> Function()? factory,
    this.events = noopAppEventLogger,
  }) : _factory = factory ?? DurableDraftStore.open;

  final AuthController auth;
  final AppLockController lock;
  final AppEventLogger events;
  final Future<DraftStore> Function() _factory;
  Future<DraftStore>? _opened;
  StreamSubscription<void>? _signedOut;
  DraftScope? _identity;
  final _cleanup = <(DraftScope, bool)>[];
  var _cleaning = false;

  /// Everything this object does to the store runs through this chain, so a
  /// write cannot land after the delete that a sign-out started.
  Future<void> _operations = Future.value();

  /// App Lock covers the app: nothing may read a draft.
  bool get visible => !lock.covered;

  bool get allowed =>
      visible &&
      auth.protectedRequestsAllowed &&
      auth.state == HermesConnectionState.ready &&
      windowSessionOwnerKey(auth) != null;

  Future<DraftStore> open() async {
    try {
      return await (_opened ??= _factory());
    } on Object {
      _opened = null;
      rethrow;
    }
  }

  DraftScope? scopeFor(String? conversationId, String? profile) {
    final server = auth.baseUrl;
    final owner = windowSessionOwnerKey(auth);
    if (!allowed ||
        server == null ||
        owner == null ||
        conversationId == null ||
        conversationId.isEmpty ||
        profile == null ||
        profile.trim().isEmpty) {
      return null;
    }
    return DraftScope(
      serverKey: server,
      accountKey: owner,
      profile: profile,
      conversationId: conversationId,
    );
  }

  /// The chat's stored draft, or null when it has none, the scope is not
  /// allowed, or the store cannot answer. Never throws.
  Future<String?> read(DraftScope? scope) async {
    if (scope == null || !allowed) return null;
    try {
      return await (await _openFor('load')).read(scope);
    } on Object {
      // The store recorded the failure; a read that cannot answer is simply
      // no draft, never a broken composer.
      return null;
    }
  }

  /// Stores the composer's text for [scope], after anything already queued.
  ///
  /// A scope whose server or account is no longer the connection's writes
  /// nothing, so a write that arrives during a sign-out, a server change or
  /// an account change cannot put a draft back. The app being locked is not
  /// a reason to drop text the user typed before it locked.
  Future<void> write(DraftScope? scope, String text) {
    if (scope == null) return Future.value();
    return _run(() async {
      if (!_sameSession(scope)) return;
      // The store records a failure of its own write; this promise rejects
      // only so the autosave stops there, and it never reports it again.
      await (await _openFor('write')).write(scope, text);
    });
  }

  /// Forgets one chat's draft now, after anything already queued. A failure
  /// is reported and thrown no further: callers may fire it and forget it.
  Future<void> delete(DraftScope? scope) {
    if (scope == null) return Future.value();
    return _run(() async {
      try {
        await (await _openFor('delete')).delete(scope);
      } on Object {
        // The store recorded it; callers may fire a delete and forget it.
      }
    });
  }

  /// Opens the store, or reports why it could not be opened and rethrows.
  /// This is the one failure the store cannot record itself.
  Future<DraftStore> _openFor(String operation) async {
    try {
      return await open();
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'a chat draft store');
      try {
        events('chat.draft.storage_failed', {
          'operation': operation,
          'reason': 'unavailable',
          'error.type': error.runtimeType.toString(),
        });
      } on Object {
        // Optional telemetry must never affect saving.
      }
      rethrow;
    }
  }

  bool _sameSession(DraftScope scope) {
    final owner = windowSessionOwnerKey(auth);
    return owner != null &&
        auth.baseUrl == scope.serverKey &&
        owner == scope.accountKey;
  }

  Future<void> _run(Future<void> Function() action) {
    final done = _operations.then((_) => action());
    _operations = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  void start() {
    auth.addListener(_changed);
    lock.addListener(_changed);
    _signedOut = auth.signedOut.listen((_) {
      if (auth.sessionExpired) {
        notifyListeners();
        return;
      }
      final identity = _identity;
      _identity = null;
      if (identity != null) {
        _cleanup.add((identity, auth.baseUrl == null));
        unawaited(_clean());
      }
      notifyListeners();
    });
    _changed();
  }

  void _changed() {
    final owner = windowSessionOwnerKey(auth);
    final server = auth.baseUrl;
    if (owner != null &&
        server != null &&
        auth.state == HermesConnectionState.ready) {
      _identity = DraftScope(
        serverKey: server,
        accountKey: owner,
        profile: null,
        conversationId: '',
      );
    }
    notifyListeners();
    if (_cleanup.isNotEmpty) unawaited(_clean());
  }

  Future<void> _clean() {
    if (_cleaning) return _operations;
    _cleaning = true;
    return _run(() async {
      try {
        while (_cleanup.isNotEmpty) {
          final (identity, serverRemoved) = _cleanup.first;
          final store = await _openFor('cleanup');
          if (serverRemoved) {
            await store.deleteServer(identity.serverKey);
          } else {
            await store.deleteAccount(identity);
          }
          _cleanup.removeAt(0);
        }
      } on Object {
        // The tombstone and the next operation keep the cleanup responsibility.
      } finally {
        _cleaning = false;
      }
    });
  }

  @override
  void dispose() {
    auth.removeListener(_changed);
    lock.removeListener(_changed);
    unawaited(_signedOut?.cancel());
    super.dispose();
  }
}
