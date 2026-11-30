import 'dart:async';

import 'package:hermes_app/src/chat/drafts/draft_scope.dart';
import 'package:hermes_app/src/chat/drafts/draft_store.dart';

/// An in-memory [DraftStore] that records what the autosave and the
/// persistence asked it to do, in call order.
class FakeDraftStore implements DraftStore {
  final values = <DraftScope, String>{};
  final calls = <String>[];
  final written = <String>[];
  final deleted = <String>[];

  /// Runs before a write answers, so a test can hold it open.
  Future<void> Function(String text)? holdWrite;

  /// Runs before a read answers, so a test can hold one scope's read open.
  Future<void> Function(DraftScope scope)? holdRead;

  /// Thrown by the next write when set.
  Object? failWrite;

  @override
  Future<String?> read(DraftScope scope) async {
    calls.add('read');
    await holdRead?.call(scope);
    return values[scope];
  }

  @override
  Future<void> write(DraftScope scope, String text) async {
    calls.add('write');
    await holdWrite?.call(text);
    final failure = failWrite;
    if (failure != null) {
      // A test throws whatever the store must survive, Error included.
      // ignore: only_throw_errors
      throw failure;
    }
    values[scope] = text;
    written.add(text);
  }

  @override
  Future<void> delete(DraftScope scope) async {
    calls.add('delete');
    values.remove(scope);
    deleted.add(scope.conversationId);
  }

  @override
  Future<void> deleteAccount(DraftScope scope) async {
    calls.add('deleteAccount');
    values.removeWhere((key, _) => key.accountKey == scope.accountKey);
  }

  @override
  Future<void> deleteServer(String serverKey) async {
    calls.add('deleteServer');
    values.removeWhere((key, _) => key.serverKey == serverKey);
  }
}
