import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;

import '../core/safe_notifier.dart';
import '../profiles/hermes_profiles_repository.dart';
import 'hermes_skills_repository.dart';
import '../telemetry/report_bug.dart';

enum SkillsStatus { loading, ready, failed, unsupported }

enum SkillFilter { all, enabled, hub, bundled, agent }

class SkillGroup {
  const SkillGroup(this.category, this.skills);

  final String category;
  final List<HermesSkill> skills;
}

/// The outcome of a lock write: accepted, refused (with Hermes' own reason
/// when it gave one), or a server without the lock route.
class SkillLockResult {
  const SkillLockResult.ok() : ok = true, reason = null, unsupported = false;

  const SkillLockResult.failed([this.reason]) : ok = false, unsupported = false;

  const SkillLockResult.unsupported()
    : ok = false,
      reason = null,
      unsupported = true;

  final bool ok;

  /// A 4xx or 5xx `detail` fit to show, else null.
  final String? reason;
  final bool unsupported;
}

/// State of the Skills page: the skills of one profile, how they are
/// narrowed, and the writes made to them.
///
/// The profile is a parameter of every call. Picking one here never switches
/// the profile the chat uses.
class SkillsController extends ChangeNotifier with SafeNotifier {
  SkillsController({
    required this.repository,
    required String? chatProfile,
    this.profiles,
    this.events = noopAppEventLogger,
  }) : _profile = chatProfile;

  static const otherCategory = 'Other';

  final HermesSkillsRepository repository;
  final HermesProfilesRepository? profiles;
  final AppEventLogger events;

  SkillsStatus _status = SkillsStatus.loading;
  List<HermesSkill> _skills = const [];
  List<HermesProfile> _profiles = const [];
  String? _profile;
  String _query = '';
  SkillFilter _filter = SkillFilter.all;
  int _generation = 0;

  /// Keyed by profile and skill, so a tap waits behind earlier writes to the
  /// same skill of the same profile, however often the profile was switched.
  final _toggles = <(String?, String), Future<bool>>{};
  final _succeeded = <String>{};

  /// Per skill with taps in flight: the value the server last confirmed, and
  /// the newest tap, which alone may put that value back.
  final _confirmed = <String, bool>{};
  final _latestToggle = <String, int>{};
  final _pending = <String, bool>{};

  /// The load generation current when a write was last confirmed; a reload
  /// started before then may have read the value from before that write.
  final _confirmedAt = <String, int>{};

  /// Per skill whose taps all finished: the value left on screen and the load
  /// generation then current. A reload started before then may have read the
  /// value from before the write, so it must not replace it.
  final _settled = <String, (bool, int)>{};
  int _toggleCount = 0;
  int _profileEpoch = 0;

  /// The lock write runs one at a time, across skills and profiles: the server
  /// keeps every lock in one record, so overlapping writes could lose one.
  Future<void> _lockQueue = Future.value();
  final _pendingLocks = <String, bool>{};
  final _lockTaps = <String, int>{};
  final _lockConfirmed = <String, bool>{};
  final _settledLocked = <String, (bool, int)>{};
  bool _lockUnsupported = false;

  SkillsStatus get status => _status;
  String? get profile => _profile;
  String get query => _query;
  SkillFilter get filter => _filter;
  bool get hasSkills => _skills.isNotEmpty;
  int get skillCount => _skills.length;
  bool get hasHubSkills => _skills.any((s) => s.source == SkillSource.hub);
  bool get locking => _pendingLocks.isNotEmpty;

  /// False after a bare 404/405 on the lock route: the detail page hides the
  /// switch on a server that predates it.
  bool get lockSupported => !_lockUnsupported;

  /// Bumped by every load; a change-invalidation read captures it so a newer
  /// load is never replaced by an older answer.
  int get generation => _generation;

  /// Starts a catalog read from a change signal. It advances the generation so
  /// a value written before the read started no longer shields its row: the
  /// catalog Hermes just reported must win.
  int beginInvalidatedRead() => ++_generation;

  /// The profiles to pick from; empty when they could not be loaded.
  List<HermesProfile> get availableProfiles => _profiles;

  HermesSkill? skill(String name) {
    for (final s in _skills) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// Every skill the screen holds, before the search and filter narrow
  /// [groups]; the palette lists what the screen has, not what it shows.
  List<HermesSkill> get allSkills => _skills;

  List<SkillGroup> get groups {
    final needle = _query.trim().toLowerCase();
    final byCategory = <String, List<HermesSkill>>{};
    for (final s in _skills) {
      if (!_matchesFilter(s)) continue;
      if (needle.isNotEmpty &&
          !s.name.toLowerCase().contains(needle) &&
          !s.description.toLowerCase().contains(needle) &&
          !s.category.toLowerCase().contains(needle)) {
        continue;
      }
      (byCategory[s.category.isEmpty ? otherCategory : s.category] ??= []).add(
        s,
      );
    }
    final names = byCategory.keys.toList()
      ..sort((a, b) {
        if (a == otherCategory) return 1;
        if (b == otherCategory) return -1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    return [
      for (final name in names)
        SkillGroup(
          name,
          byCategory[name]!..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          ),
        ),
    ];
  }

  bool _matchesFilter(HermesSkill s) => switch (_filter) {
    SkillFilter.all => true,
    SkillFilter.enabled => s.enabled,
    SkillFilter.hub => s.source == SkillSource.hub,
    SkillFilter.bundled => s.source == SkillSource.bundled,
    SkillFilter.agent => s.source == SkillSource.agent,
  };

  void setQuery(String value) {
    _query = value;
    notifyListeners();
  }

  void setFilter(SkillFilter value) {
    _filter = value;
    notifyListeners();
  }

  void clearFilters() {
    _query = '';
    _filter = SkillFilter.all;
    notifyListeners();
  }

  /// Loads the skills of the selected profile. A reply that arrives after the
  /// profile changed is dropped. [quiet] keeps the list on screen meanwhile.
  Future<void> load({bool quiet = false}) async {
    final generation = ++_generation;
    if (!quiet) {
      _status = SkillsStatus.loading;
      notifyListeners();
    }
    try {
      final skills = await repository.list(profile: _profile);
      if (generation != _generation) return;
      _skills = _withPendingWrites(skills, generation);
      _status = SkillsStatus.ready;
    } on SkillsUnsupported {
      if (generation != _generation) return;
      _status = SkillsStatus.unsupported;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the skills list');
      if (generation != _generation) return;
      if (quiet && _status == SkillsStatus.ready) return;
      _status = SkillsStatus.failed;
    }
    notifyListeners();
  }

  Future<void> loadProfiles() async {
    try {
      final overview = await profiles?.load();
      if (overview == null) return;
      _profiles = overview.profiles;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the skills profiles');
      _profiles = const [];
    }
    notifyListeners();
  }

  Future<void> selectProfile(String name) {
    if (name == _profile) return Future.value();
    _profile = name;
    _skills = const [];
    _profileEpoch++;
    _confirmed.clear();
    _latestToggle.clear();
    _pending.clear();
    _confirmedAt.clear();
    _settled.clear();
    _settledLocked.clear();
    _lockConfirmed.clear();
    _pendingLocks.clear();
    _lockTaps.clear();
    _succeeded.clear();
    return load();
  }

  /// Switches a skill at once and tells the server; goes back and returns
  /// false when that fails. Taps on one skill are sent in the order made.
  Future<bool> toggle(String name, bool enabled) {
    final current = skill(name)?.enabled;
    if (current == null) return Future.value(false);
    final profile = _profile;
    final tap = ++_toggleCount;
    final epoch = _profileEpoch;
    _confirmed.putIfAbsent(name, () => current);
    _latestToggle[name] = tap;
    _pending[name] = enabled;
    _settled.remove(name);
    final key = (profile, name);
    _set(name, enabled);
    late final Future<bool> done;
    done = (_toggles[key] ?? Future<bool>.value(true)).then((_) async {
      bool ok;
      try {
        await repository.setEnabled(name, enabled, profile: profile);
        _log('toggle', 'ok');
        ok = true;
      } on Object {
        _log('toggle', 'error');
        ok = false;
      }
      if (identical(_toggles[key], done)) unawaited(_toggles.remove(key));
      // A tap made for another profile says nothing about this one.
      if (epoch != _profileEpoch) return ok;
      if (ok) {
        _confirmed[name] = enabled;
        _confirmedAt[name] = _generation;
        _succeeded.add(name);
      }
      if (_latestToggle[name] == tap) {
        _latestToggle.remove(name);
        _pending.remove(name);
        _confirmedAt.remove(name);
        final confirmed = _confirmed.remove(name)!;
        // A run of failures may still have reached the server, so only a
        // confirmed write is shielded from a stale reload.
        if (_succeeded.remove(name)) _settled[name] = (confirmed, _generation);
        if (!ok) _set(name, confirmed);
      }
      return ok;
    });
    _toggles[key] = done;
    return done;
  }

  /// Locks the skill against agent edits at once and tells the server; goes
  /// back to what was on screen before the tap on failure. Writes are sent one
  /// at a time, and the newest tap for a skill alone rolls that skill back.
  Future<SkillLockResult> setLocked(String name, bool locked) {
    final current = skill(name)?.locked;
    if (current == null) return Future.value(const SkillLockResult.failed());
    if (current == locked) return Future.value(const SkillLockResult.ok());
    final profile = _profile;
    final epoch = _profileEpoch;
    final tap = (_lockTaps[name] ?? 0) + 1;
    _lockTaps[name] = tap;
    // A tap made when nothing is in flight rebases on what the screen shows
    // now: another client may have changed it since this controller's last
    // write, and a failure must not go back to that older value.
    if (!_pendingLocks.containsKey(name)) _lockConfirmed[name] = current;
    _settledLocked.remove(name);
    _pendingLocks[name] = locked;
    _setLocked(name, locked);
    late final Future<SkillLockResult> done;
    done = _lockQueue.then((_) async {
      var result = const SkillLockResult.failed();
      try {
        await repository.setLocked(name, locked, profile: profile);
        _log('lock', 'ok');
        result = const SkillLockResult.ok();
      } on SkillsUnsupported {
        _log('lock', 'unsupported');
        result = const SkillLockResult.unsupported();
      } on SkillsRejected catch (e) {
        _log('lock', 'error');
        result = SkillLockResult.failed(e.message);
      } on Object {
        _log('lock', 'error');
      }
      if (result.unsupported) _lockUnsupported = true;
      // A write made for another profile says nothing about this one.
      if (epoch != _profileEpoch || disposed) return result;
      if (result.ok) {
        // The server now holds this value; a later tap rebases on it, or on
        // what a reload shows if another client changed it meanwhile.
        _lockConfirmed[name] = locked;
      }
      if (_lockTaps[name] != tap) return result;
      _pendingLocks.remove(name);
      _lockTaps.remove(name);
      if (result.ok) {
        _settledLocked[name] = (locked, _generation);
      } else {
        _setLocked(name, _lockConfirmed.remove(name) ?? current);
      }
      return result;
    });
    _lockQueue = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// Applies a catalog read from a change signal, keeping filters, selection
  /// and any write in flight. A read for another profile or one that a newer
  /// load superseded is dropped.
  bool applyInvalidated(
    List<HermesSkill> skills, {
    required int generation,
    required String profile,
  }) {
    if (disposed || profile != _profile || generation != _generation) {
      return false;
    }
    _skills = _withPendingWrites(skills, generation);
    _status = SkillsStatus.ready;
    notifyListeners();
    return true;
  }

  /// A failed invalidation read leaves a ready page's list alone, but a page
  /// still waiting for its first answer would otherwise stay on the spinner:
  /// that read advanced the generation, so the first load's answer is gone.
  void invalidationFailed() {
    if (_status != SkillsStatus.loading) return;
    _status = SkillsStatus.failed;
    notifyListeners();
  }

  /// A reload that lands while writes are in flight must not undo them on
  /// screen. What it read becomes the value a failed tap goes back to, unless
  /// the reload started before a write was confirmed and so may be stale.
  List<HermesSkill> _withPendingWrites(
    List<HermesSkill> skills,
    int generation,
  ) {
    _settled.removeWhere((_, s) => generation > s.$2);
    _settledLocked.removeWhere((_, s) => generation > s.$2);
    if (_pending.isEmpty &&
        _settled.isEmpty &&
        _pendingLocks.isEmpty &&
        _settledLocked.isEmpty) {
      return skills;
    }
    for (final s in skills) {
      if (_pending.containsKey(s.name) &&
          generation > (_confirmedAt[s.name] ?? -1)) {
        _confirmed[s.name] = s.enabled;
      }
    }
    return [
      for (final s in skills)
        s.copyWith(
          enabled: _pending.containsKey(s.name)
              ? _pending[s.name]
              : _settled.containsKey(s.name)
              ? _settled[s.name]!.$1
              : null,
          locked: _pendingLocks.containsKey(s.name)
              ? _pendingLocks[s.name]
              : _settledLocked[s.name]?.$1,
        ),
    ];
  }

  void _set(String name, bool enabled) {
    _skills = [
      for (final s in _skills)
        s.name == name ? s.copyWith(enabled: enabled) : s,
    ];
    notifyListeners();
  }

  void _setLocked(String name, bool locked) {
    _skills = [
      for (final s in _skills) s.name == name ? s.copyWith(locked: locked) : s,
    ];
    notifyListeners();
  }

  /// Returns null on success, else a message fit to show the user.
  Future<String?> save(String name, String content) =>
      _write('save', () => repository.save(name, content, profile: _profile));

  Future<String?> create(String name, String content, {String? category}) =>
      _write(
        'create',
        () => repository.create(
          name,
          content,
          category: category,
          profile: _profile,
        ),
      );

  Future<String?> _write(String op, Future<void> Function() call) async {
    try {
      await call();
    } on SkillsRejected catch (e) {
      _log(op, 'rejected');
      return e.message;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'a skill change');
      _log(op, 'error');
      return 'Could not reach the server';
    }
    _log(op, 'ok');
    await load(quiet: true);
    return null;
  }

  /// Never carries a skill name or its text, and never breaks the write.
  void _log(String op, String result) {
    try {
      events('skills.write', {'op': op, 'result': result});
    } on Object {
      // Telemetry must not affect the app.
    }
  }
}
