import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_otel/flutter_otel.dart';

import '../queue_storage/queue_directory.dart';
import '../report_chat_bug.dart';
import 'draft_keys.dart';
import 'draft_scope.dart';
import 'draft_store.dart';

/// The drafts on the device, sealed with AES-256-GCM under a key per account
/// from secure storage, in the folder the durable queue already protects.
///
/// Each row is bound to its scope through the additional data, so a row moved
/// to another profile, chat, account or server does not decrypt. Rows are only
/// ever written by the main window and only one at a time: a chain per
/// directory plus a file lock, as the queue store does.
///
/// A deletion writes a tombstone first, so an interrupted sign-out is retried
/// by the next operation instead of leaving rows no one would delete.
class DurableDraftStore implements DraftStore {
  DurableDraftStore({
    required this.directory,
    required this.keys,
    this.tracer,
    this.events = noopAppEventLogger,
  });

  final Directory directory;
  final DraftKeys keys;
  final Tracer? tracer;
  final AppEventLogger events;

  final _cipher = AesGcm.with256bits();
  static final _locks = <String, Future<void>>{};
  static const _row = 'draft.rec';
  static const _tombstone = '.draftdelete';
  static final _separators = RegExp(r'[/\\]');

  /// Whether [path] names a stored draft. The separator is whichever the
  /// platform uses: a listing on Windows gives `C:\...\draft.rec`, so a
  /// check for `/draft.rec` would find no row there and never enforce the cap.
  @visibleForTesting
  static bool isDraftRowPath(String path) =>
      path.split(_separators).last == _row;

  static Future<DurableDraftStore> open({
    DraftKeys? keys,
    Tracer? tracer,
    AppEventLogger events = noopAppEventLogger,
  }) async => DurableDraftStore(
    directory: Directory('${(await queueDirectory()).path}/drafts'),
    keys: keys ?? SecureDraftKeys(),
    tracer: tracer,
    events: events,
  );

  /// Completes once no operation on [directory] is running or queued. Tests
  /// use it before deleting a temp directory, so an unawaited write cannot
  /// land in a tree being removed. Fails after [timeout] instead of hanging.
  @visibleForTesting
  static Future<void> settle(
    Directory directory, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final key = directory.absolute.path;
    final deadline = DateTime.now().add(timeout);
    Future<void>? seen;
    while (true) {
      final tail = _locks[key];
      if (tail == null || identical(tail, seen)) return;
      seen = tail;
      await tail.timeout(
        deadline.difference(DateTime.now()),
        onTimeout: () => throw StateError(
          'Draft store operations did not settle within $timeout',
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
  }

  String _hash(String value) => sha256.convert(utf8.encode(value)).toString();
  String _server(DraftScope scope) => _hash(scope.serverKey);
  String _account(DraftScope scope) =>
      _hash('${scope.serverKey}\u0000${scope.accountKey}');
  String _scope(DraftScope scope) => _hash(jsonEncode(scope.toJson()));
  Directory _accountDir(DraftScope scope) =>
      Directory('${directory.path}/${_server(scope)}/${_account(scope)}');
  Directory _folder(DraftScope scope) =>
      Directory('${_accountDir(scope).path}/${_scope(scope)}');
  File _rowFile(DraftScope scope) => File('${_folder(scope).path}/$_row');

  List<int> _aad(DraftScope scope) => utf8.encode(
    'draft.v1/${_server(scope)}/${_account(scope)}/${_scope(scope)}/$_row',
  );

  String _newName() => List.generate(
    16,
    (_) => Random.secure().nextInt(256),
  ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();

  Future<T> _run<T>(String operation, Future<T> Function() body) {
    final previous = _locks[directory.absolute.path] ?? Future.value();
    final result = previous.then((_) async {
      Span? span;
      _quiet(
        () => span = tracer?.startSpan(
          'chat.draft.storage',
          attributes: {'operation': operation},
        ),
      );
      RandomAccessFile? lock;
      try {
        await directory.create(recursive: true);
        lock = await File('${directory.path}/.lock')
            .open(mode: FileMode.append);
        await lock.lock(FileLock.blockingExclusive);
        await _retryCleanup();
        final value = await body();
        _quiet(() => span?.setAttribute('outcome', 'completed'));
        return value;
      } on Object catch (error, stack) {
        // The one place a storage failure is recorded: the event carries the
        // reason, and a programming error also reaches the crash reporter.
        // Callers above never report the same failure again.
        _failure(operation, error: error);
        reportChatBug(error, stack, 'a chat draft store');
        _quiet(() => span?.setAttribute('outcome', 'failed'));
        rethrow;
      } finally {
        if (lock != null) {
          await lock.unlock();
          await lock.close();
        }
        _quiet(() => span?.end());
      }
    });
    _locks[directory.absolute.path] = result.then<void>(
      (_) {},
      onError: (Object _) {},
    );
    return result;
  }

  void _quiet(void Function() action) {
    try {
      action();
    } on Object {
      // Optional telemetry must never affect persistence.
    }
  }

  void _failure(
    String operation, {
    Object? error,
    String reason = 'unavailable',
  }) {
    try {
      events('chat.draft.storage_failed', {
        'operation': operation,
        'reason': error is DraftStorageException ? error.reason : reason,
        'error.type': error?.runtimeType.toString() ?? 'none',
      });
    } on Object {
      // Optional telemetry must never affect persistence.
    }
  }

  Future<SecretKey> _key(DraftScope scope, {bool create = false}) async {
    if (await File('${directory.path}/${_server(scope)}$_tombstone').exists() ||
        await File('${_accountDir(scope).path}$_tombstone').exists()) {
      throw const DraftStorageException('cleanup_pending');
    }
    final raw = await keys.read(_account(scope));
    if (raw != null && raw.length == 32) return SecretKey(raw);
    if (!create) {
      throw DraftStorageException(
        raw == null ? 'key_unavailable' : 'invalid_key',
      );
    }
    // A write with no key for its account: the key was lost (a keychain
    // reset) or unreadable, so the rows sealed with it can never be read
    // again. They go, and a fresh key starts the account over.
    final account = _accountDir(scope);
    if (await account.exists()) await _dropUnreadableRows(account);
    final key = await _cipher.newSecretKey();
    await keys.write(_account(scope), await key.extractBytes());
    return key;
  }

  /// Deletes every row of [account], whose key is gone. A failure is recorded
  /// and never blocks the write that runs with the fresh key.
  Future<void> _dropUnreadableRows(Directory account) async {
    try {
      await for (final entry in account.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entry is File && isDraftRowPath(entry.path)) await entry.delete();
      }
    } on Object catch (error) {
      _failure('cleanup', error: error);
    }
  }

  Future<void> _atomic(File file, List<int> bytes) async {
    final temp = File('${file.path}.${_newName()}.tmp');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<List<int>> _unseal(DraftScope scope, SecretKey key) async =>
      _cipher.decrypt(
        SecretBox.fromConcatenation(
          await _rowFile(scope).readAsBytes(),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: key,
        aad: _aad(scope),
      );

  Future<String?> _read(DraftScope scope) async {
    if (!await _rowFile(scope).exists()) return null;
    final SecretKey key;
    try {
      key = await _key(scope);
    } on DraftStorageException catch (error) {
      // Without its key the row cannot be opened: that is no draft, not a
      // broken screen. A later write makes a fresh key and replaces it.
      _failure('load', error: error);
      return null;
    }
    try {
      final value = jsonDecode(
        utf8.decode(await _unseal(scope, key)),
      ) as Map<String, dynamic>;
      if (value['version'] != 1 ||
          jsonEncode(value['scope']) != jsonEncode(scope.toJson())) {
        throw const FormatException();
      }
      final text = value['text'];
      if (text is! String) throw const FormatException();
      return text.isEmpty ? null : text;
    } on Object catch (error) {
      _failure('load', error: error, reason: 'corrupt_row');
      return null;
    }
  }

  @override
  Future<String?> read(DraftScope scope) => _run('load', () => _read(scope));

  Future<void> _write(DraftScope scope, String text) async {
    if (text.isEmpty) return _deleteOne(scope);
    if (!draftFits(text)) throw const DraftStorageException('text_too_long');
    final key = await _key(scope, create: true);
    await _folder(scope).create(recursive: true);
    final box = await _cipher.encrypt(
      utf8.encode(
        jsonEncode({'version': 1, 'scope': scope.toJson(), 'text': text}),
      ),
      secretKey: key,
      aad: _aad(scope),
    );
    await _atomic(_rowFile(scope), box.concatenation());
    await _evictOldest(scope);
  }

  @override
  Future<void> write(DraftScope scope, String text) =>
      _run('write', () => _write(scope, text));

  /// Removes the least recently written drafts of the account while it holds
  /// more than [kMaxStoredDrafts]. A failure is recorded and never fails the
  /// save that triggered it.
  Future<void> _evictOldest(DraftScope scope) async {
    try {
      final account = _accountDir(scope);
      if (!await account.exists()) return;
      final rows = <({File file, DateTime at})>[];
      await for (final entry in account.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entry is! File || !isDraftRowPath(entry.path)) continue;
        rows.add((file: entry, at: await entry.lastModified()));
      }
      if (rows.length <= kMaxStoredDrafts) return;
      var over = rows.length - kMaxStoredDrafts;
      final current = _rowFile(scope).path;
      rows.sort((a, b) => a.at.compareTo(b.at));
      for (final row in rows) {
        if (over <= 0) break;
        if (row.file.path == current) continue;
        await row.file.delete();
        await _removeEmptyParent(row.file.parent);
        over--;
      }
    } on Object catch (error) {
      _failure('cleanup', error: error);
    }
  }

  Future<void> _removeEmptyParent(Directory folder) async {
    try {
      if (await folder.exists() && await folder.list().isEmpty) {
        await folder.delete();
      }
    } on Object catch (error) {
      _failure('cleanup', error: error);
    }
  }

  Future<void> _deleteOne(DraftScope scope) async {
    final folder = _folder(scope);
    if (!await folder.exists()) return;
    await _delete(folder);
  }

  @override
  Future<void> delete(DraftScope scope) =>
      _run('delete', () => _deleteOne(scope));

  @override
  Future<void> deleteAccount(DraftScope scope) => _run(
    'delete',
    () => _delete(_accountDir(scope), account: _account(scope)),
  );

  @override
  Future<void> deleteServer(String serverKey) => _run(
    'delete',
    () => _delete(
      Directory('${directory.path}/${_hash(serverKey)}'),
      server: true,
    ),
  );

  Future<void> _delete(
    Directory target, {
    String? account,
    bool server = false,
  }) async {
    final tombstone = File('${target.path}$_tombstone');
    await tombstone.parent.create(recursive: true);
    await tombstone.writeAsString(
      jsonEncode({'account': account, 'server': server}),
      flush: true,
    );
    if (server && await target.exists()) {
      for (final entry in await target.list(followLinks: false).toList()) {
        if (entry is Directory) {
          await keys.delete(
            entry.uri.pathSegments.where((part) => part.isNotEmpty).last,
          );
        }
      }
    } else if (account != null) {
      await keys.delete(account);
    }
    if (await target.exists()) await target.delete(recursive: true);
    await tombstone.delete();
  }

  Future<void> _retryCleanup() async {
    if (!await directory.exists()) return;
    final tombstones = await directory
        .list(recursive: true, followLinks: false)
        .where((entry) => entry is File && entry.path.endsWith(_tombstone))
        .toList();
    for (final tombstone in tombstones) {
      if (!await tombstone.exists()) continue;
      try {
        final value = jsonDecode(
          await File(tombstone.path).readAsString(),
        ) as Map<String, dynamic>;
        await _delete(
          Directory(
            tombstone.path.substring(
              0,
              tombstone.path.length - _tombstone.length,
            ),
          ),
          account: value['account'] as String?,
          server: value['server'] == true,
        );
      } on Object catch (error) {
        _failure('cleanup', error: error);
      }
    }
  }
}
