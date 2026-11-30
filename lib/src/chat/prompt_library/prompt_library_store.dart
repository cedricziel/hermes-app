import 'dart:convert';

import 'package:characters/characters.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/safe_notifier.dart';
import '../../settings/report_unreadable_prefs.dart';
import '../report_chat_bug.dart';
import 'prompt_library_scope.dart';
import 'saved_prompt.dart';

/// The prompts one person saved for one server, kept in the device's
/// preferences under a key made from the server and the account, and never
/// sent anywhere.
///
/// A store is cheap: it reads once on [load] and writes its whole list after
/// each change through one serialized chain. Corrupt rows are skipped, never
/// thrown; a value that is not a list reads as an empty library. A write that
/// fails rolls the change back and reports [PromptSaveResult.notStored], so
/// the editor never closes on a prompt that was not stored.
class PromptLibraryStore extends ChangeNotifier with SafeNotifier {
  PromptLibraryStore({
    required this.scope,
    SharedPreferencesAsync? prefs,
    this.events = noopAppEventLogger,
  }) : _prefs = prefs ?? SharedPreferencesAsync();

  final PromptLibraryScope scope;
  final SharedPreferencesAsync _prefs;
  final AppEventLogger events;

  List<SavedPrompt> _prompts = const [];
  bool _loaded = false;
  bool _touched = false;

  /// Set by [clearStored] and [dispose]: no write may start or land after
  /// it, so a save in flight at sign-out cannot write the library back after
  /// it was deleted.
  bool _deleted = false;
  Future<void> _writes = Future.value();
  var _idSequence = 0;

  bool get loaded => _loaded;

  /// Newest-updated first; ties keep their stored order.
  List<SavedPrompt> get prompts => _prompts;

  int get count => _prompts.length;

  /// Where this library lives in the preferences. It holds no server address,
  /// account name, profile or prompt text in its name.
  String get storageKey => scope.storageKey;

  Future<void> load() async {
    List<SavedPrompt> read;
    try {
      read = _parse(await _prefs.getString(storageKey));
    } on Object catch (error, stack) {
      reportUnreadablePrefs(error, stack, 'the saved prompt library');
      read = const [];
    }
    if (_touched) {
      // A save landed while the read was out; keep what the user made.
      _loaded = true;
      notifyListeners();
      return;
    }
    _prompts = read;
    _loaded = true;
    notifyListeners();
  }

  Future<PromptSaveResult> create({
    required String title,
    required String body,
  }) async {
    final checked = _check(title: title, body: body);
    if (checked.refused != null) {
      events('chat.prompt_library.saved', {
        'outcome': checked.refused!.name,
        'created': false,
      });
      return checked.refused!;
    }
    if (_prompts.length >= kMaxPrompts) {
      events('chat.prompt_library.saved', {
        'outcome': PromptSaveResult.full.name,
        'created': false,
      });
      return PromptSaveResult.full;
    }
    _touched = true;
    final previous = _prompts;
    final now = clock.now().toLocal();
    final prompt = SavedPrompt(
      id: _nextId(now),
      title: checked.title!,
      body: checked.body!,
      createdAt: now,
      updatedAt: now,
    );
    _prompts = [prompt, ..._prompts];
    notifyListeners();
    if (!await _save()) {
      _prompts = _deleted ? const [] : previous;
      if (!_deleted) notifyListeners();
      events('chat.prompt_library.saved', {
        'outcome': PromptSaveResult.notStored.name,
        'created': false,
      });
      return PromptSaveResult.notStored;
    }
    events('chat.prompt_library.saved', {
      'outcome': PromptSaveResult.saved.name,
      'created': true,
    });
    return PromptSaveResult.saved;
  }

  /// Changes an existing prompt: its created time stays, its updated time
  /// moves. An [id] the library no longer holds stores nothing and reports
  /// [PromptSaveResult.missing].
  Future<PromptSaveResult> update(
    String id, {
    required String title,
    required String body,
  }) async {
    final checked = _check(title: title, body: body);
    if (checked.refused != null) {
      events('chat.prompt_library.saved', {
        'outcome': checked.refused!.name,
        'created': false,
      });
      return checked.refused!;
    }
    final index = _prompts.indexWhere((prompt) => prompt.id == id);
    if (index < 0) {
      events('chat.prompt_library.saved', {
        'outcome': PromptSaveResult.missing.name,
        'created': false,
      });
      return PromptSaveResult.missing;
    }
    _touched = true;
    final previous = _prompts;
    final updated = _prompts[index].copyWith(
      title: checked.title!,
      body: checked.body!,
      updatedAt: clock.now().toLocal(),
    );
    _prompts = [
      updated,
      for (final prompt in _prompts)
        if (prompt.id != id) prompt,
    ];
    notifyListeners();
    if (!await _save()) {
      _prompts = _deleted ? const [] : previous;
      if (!_deleted) notifyListeners();
      events('chat.prompt_library.saved', {
        'outcome': PromptSaveResult.notStored.name,
        'created': false,
      });
      return PromptSaveResult.notStored;
    }
    events('chat.prompt_library.saved', {
      'outcome': PromptSaveResult.saved.name,
      'created': false,
    });
    return PromptSaveResult.saved;
  }

  /// Removes one prompt; false, with the prompt kept, when the write failed.
  Future<bool> delete(String id) async {
    final before = _prompts.length;
    _touched = true;
    final previous = _prompts;
    _prompts = [
      for (final prompt in _prompts)
        if (prompt.id != id) prompt,
    ];
    if (_prompts.length == before) {
      events('chat.prompt_library.deleted', {'outcome': 'missing'});
      return true;
    }
    notifyListeners();
    if (!await _save()) {
      _prompts = _deleted ? const [] : previous;
      if (!_deleted) notifyListeners();
      events('chat.prompt_library.deleted', {'outcome': 'failed'});
      return false;
    }
    events('chat.prompt_library.deleted', {'outcome': 'deleted'});
    return true;
  }

  /// Deletes this scope's stored prompts (sign-out, server change): no new
  /// write starts, a write already in flight is waited for, and only then is
  /// the key removed, so nothing can write the library back afterwards.
  Future<void> clearStored() async {
    _deleted = true;
    _prompts = const [];
    await _writes;
    await deleteStored(scope, prefs: _prefs);
  }

  /// Deletes [scope]'s prompts from the preferences. A failure is reported and
  /// swallowed: sign-out must finish.
  static Future<void> deleteStored(
    PromptLibraryScope scope, {
    SharedPreferencesAsync? prefs,
  }) async {
    try {
      await (prefs ?? SharedPreferencesAsync()).remove(scope.storageKey);
    } on Object catch (error, stack) {
      // A store that cannot be written also cannot be cleared; the next
      // sign-in of the same account would read it again, so the failure is
      // visible to the crash reporter although nothing can be done now.
      reportChatBug(error, stack, 'a saved prompt library clear');
    }
  }

  ({String? title, String? body, PromptSaveResult? refused}) _check({
    required String title,
    required String body,
  }) {
    final trimmedTitle = title.trim();
    final trimmedBody = body.trim();
    if (trimmedTitle.isEmpty) {
      return (title: null, body: null, refused: PromptSaveResult.titleEmpty);
    }
    if (trimmedBody.isEmpty) {
      return (title: null, body: null, refused: PromptSaveResult.bodyEmpty);
    }
    if (trimmedTitle.characters.length > kMaxPromptTitleLength) {
      return (title: null, body: null, refused: PromptSaveResult.titleTooLong);
    }
    if (trimmedBody.characters.length > kMaxPromptBodyLength) {
      return (title: null, body: null, refused: PromptSaveResult.bodyTooLong);
    }
    return (title: trimmedTitle, body: trimmedBody, refused: null);
  }

  String _nextId(DateTime now) {
    _idSequence++;
    return '${now.microsecondsSinceEpoch.toRadixString(36)}-$_idSequence';
  }

  Future<bool> _save() {
    if (_deleted) return Future.value(false);
    final encoded = jsonEncode([
      for (final prompt in _prompts) prompt.toJson(),
    ]);
    final write = _writes.then((_) async {
      // A clear that landed while this write waited wins: nothing is written.
      if (_deleted) return false;
      try {
        await _prefs.setString(storageKey, encoded);
        // A clear that landed during the write has already removed the key,
        // or is about to; the caller must not report this as stored.
        return !_deleted;
      } on Object catch (error, stack) {
        // A broken store reaches the crash reporter; the caller rolls back
        // and tells the user nothing was stored.
        reportChatBug(error, stack, 'a saved prompt library write');
        return false;
      }
    });
    // One write at a time: each save waits for the one before it.
    _writes = write.then((_) {});
    return write;
  }

  @override
  void dispose() {
    _deleted = true;
    super.dispose();
  }

  static List<SavedPrompt> _parse(String? stored) {
    if (stored == null || stored.trim().isEmpty) return const [];
    final Object? decoded;
    try {
      decoded = jsonDecode(stored);
    } on FormatException {
      return const [];
    }
    if (decoded is! List) return const [];
    return [for (final row in decoded) ?SavedPrompt.tryParse(row)]
      ..sort((a, b) {
        final byUpdate = b.updatedAt.compareTo(a.updatedAt);
        return byUpdate != 0 ? byUpdate : b.createdAt.compareTo(a.createdAt);
      });
  }
}
