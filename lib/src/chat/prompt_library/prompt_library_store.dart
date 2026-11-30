import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/safe_notifier.dart';
import '../../settings/report_unreadable_prefs.dart';
import '../report_chat_bug.dart';
import 'saved_prompt.dart';

/// The prompts the user saved, kept in the device's preferences and never
/// sent anywhere.
///
/// A store is cheap: it reads once on [load] and writes its whole list after
/// each change through one serialized chain. Corrupt rows are skipped, never
/// thrown; a value that is not a list reads as an empty library.
class PromptLibraryStore extends ChangeNotifier with SafeNotifier {
  PromptLibraryStore({
    SharedPreferencesAsync? prefs,
    this.events = noopAppEventLogger,
  }) : _prefs = prefs ?? SharedPreferencesAsync();

  static const String storageKey = 'hermes.prompt_library';

  final SharedPreferencesAsync _prefs;
  final AppEventLogger events;

  List<SavedPrompt> _prompts = const [];
  bool _loaded = false;
  bool _touched = false;
  Future<void> _writes = Future.value();
  var _idSequence = 0;

  bool get loaded => _loaded;

  /// Newest-updated first; ties keep their stored order.
  List<SavedPrompt> get prompts => _prompts;

  int get count => _prompts.length;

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

  /// The prompts whose title or body contains [query], ignoring case. An
  /// empty query lists everything.
  List<SavedPrompt> search(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return _prompts;
    return [
      for (final prompt in _prompts)
        if (prompt.title.toLowerCase().contains(needle) ||
            prompt.body.toLowerCase().contains(needle))
          prompt,
    ];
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
    await _save();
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
    await _save();
    events('chat.prompt_library.saved', {
      'outcome': PromptSaveResult.saved.name,
      'created': false,
    });
    return PromptSaveResult.saved;
  }

  Future<void> delete(String id) async {
    final before = _prompts.length;
    _touched = true;
    _prompts = [
      for (final prompt in _prompts)
        if (prompt.id != id) prompt,
    ];
    if (_prompts.length == before) {
      events('chat.prompt_library.deleted', {'outcome': 'missing'});
      return;
    }
    notifyListeners();
    await _save();
    events('chat.prompt_library.deleted', {'outcome': 'deleted'});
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
    if (trimmedTitle.length > kMaxPromptTitleLength) {
      return (title: null, body: null, refused: PromptSaveResult.titleTooLong);
    }
    if (trimmedBody.length > kMaxPromptBodyLength) {
      return (title: null, body: null, refused: PromptSaveResult.bodyTooLong);
    }
    return (title: trimmedTitle, body: trimmedBody, refused: null);
  }

  String _nextId(DateTime now) {
    _idSequence++;
    return '${now.microsecondsSinceEpoch.toRadixString(36)}-$_idSequence';
  }

  Future<void> _save() {
    final encoded = jsonEncode([
      for (final prompt in _prompts) prompt.toJson(),
    ]);
    _writes = _writes.then((_) async {
      try {
        await _prefs.setString(storageKey, encoded);
      } on Object catch (error, stack) {
        // Preferences are optional storage, so the list stays usable in
        // memory; a broken store still reaches the crash reporter.
        reportChatBug(error, stack, 'a saved prompt library write');
      }
    });
    return _writes;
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
