import 'package:flutter/foundation.dart';

import '../core/safe_notifier.dart';
import '../telemetry/report_bug.dart';
import 'hermes_profiles_repository.dart';

/// The server's profiles and the one the chat works in, shared by the Mac
/// sidebar's profile switcher, the Profiles page and the chat.
///
/// The chat reports the profile it shows through [showing] and carries out a
/// switch through the handler it [attach]es.
class ChatProfiles extends ChangeNotifier with SafeNotifier {
  ChatProfiles(this.repository);

  final HermesProfilesRepository repository;

  List<HermesProfile> _profiles = const [];
  List<HermesProfile> get profiles => _profiles;

  bool _failed = false;
  bool _loaded = false;

  /// Whether the last listing failed.
  bool get failed => _failed;

  /// Whether a listing has finished, successfully or not.
  bool get loaded => _loaded;

  String? _current;

  /// The profile the chat shows; null until it says.
  String? get current => _current;

  ValueChanged<String>? _onSwitch;
  int _selectionGeneration = 0;
  int? _pendingSelection;
  String? _reportedProfile;

  /// Lets the chat follow a switch made here; null detaches it.
  void attach(ValueChanged<String>? onSwitch) => _onSwitch = onSwitch;

  /// Counts list requests, so only the newest one writes [profiles]. A listing
  /// that started before a create can answer after it with a list that predates
  /// the profile, and what the create acknowledged is newer than that read.
  int _listEpoch = 0;

  Future<void> load() async {
    final epoch = ++_listEpoch;
    try {
      final profiles = await repository.list();
      if (disposed || epoch != _listEpoch) return;
      _profiles = profiles;
      _failed = false;
    } on Object catch (error, stack) {
      reportBug(error, stack, 'a profile list read');
      if (disposed || epoch != _listEpoch) return;
      _failed = true;
    }
    _loaded = true;
    notifyListeners();
  }

  void showing(String? profile) {
    _reportedProfile = profile;
    if (_pendingSelection != null || profile == _current) return;
    _current = profile;
    notifyListeners();
  }

  /// Selects [name] for chatting without changing the server default. Returns
  /// false if the profile list cannot be read or [name] is no longer available.
  ///
  /// A pick needs its own successful read to switch: a read a newer one has
  /// overtaken, or one that failed, cannot prove that [name] is still there,
  /// and the list it would check against is older than the server's answer.
  Future<bool> switchTo(String name) async {
    final generation = ++_selectionGeneration;
    _pendingSelection = null;
    if (name == _current) return true;
    final epoch = ++_listEpoch;
    _pendingSelection = generation;
    List<HermesProfile>? available;
    try {
      available = await repository.list();
    } on Object catch (error, stack) {
      reportBug(error, stack, 'a profile read before a switch');
      available = null;
    }
    if (disposed || generation != _selectionGeneration) return false;
    _pendingSelection = null;
    if (epoch != _listEpoch) {
      // The pick's list is older than a read that already owns the list: it
      // proves nothing, but the chat still reports the profile it loaded.
      _rejectSelection();
      return false;
    }
    if (available == null) {
      // No newer read exists to answer instead: the page offers Retry, and
      // one notification already carries the restored profile and the failure.
      _failed = true;
      _rejectSelection();
      return false;
    }
    _profiles = available;
    _failed = false;
    if (!available.any((profile) => profile.name == name)) {
      _rejectSelection();
      return false;
    }
    _current = name;
    notifyListeners();
    _onSwitch?.call(name);
    return true;
  }

  /// Puts the chat back on the profile it reports, and tells listeners even
  /// when that name did not change: the read that rejected the pick may also
  /// have taken a profile out of the list.
  void _rejectSelection() {
    _current = _reportedProfile;
    notifyListeners();
  }

  /// Creates [name] and lists the profiles again. Throws what the dashboard
  /// answered when it refuses.
  ///
  /// The profile the server made is listed at once, before the read below: a
  /// read that fails must not leave a profile that exists out of the
  /// switcher, and the read is the slower of the two. Publishing it retires
  /// every listing already in flight, so none of them can answer afterwards
  /// with a list that predates the profile.
  Future<void> create(String name, {String? description}) async {
    final created = await repository.create(name, description: description);
    if (disposed) return;
    _listEpoch++;
    if (_profiles.every((profile) => profile.name != created.name)) {
      _profiles = [..._profiles, created];
      notifyListeners();
    }
    await load();
  }
}
