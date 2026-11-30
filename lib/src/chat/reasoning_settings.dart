import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../settings/report_unreadable_prefs.dart';
import '../telemetry/breadcrumbs.dart';

const _prefsKey = 'hermes.chat.stream_reasoning';

/// Whether the app asks Hermes to show the model's reasoning for the turns it
/// runs. On by default, as Hermes' own display default is: the reply then shows
/// its reasoning as it arrives, in a folded block above the answer.
///
/// Hermes streams `reasoning.delta` only while its own reasoning display is on,
/// and the pinned dashboard offers no session-only switch for that: the one call
/// both of its gateways understand is `config.set {key: 'reasoning'}`, the same
/// display setting its `/reasoning show|hide` writes. So the choice is applied
/// to Hermes' display setting for the chat's profile — one write per runtime
/// session and connection, and again when the switch changes — and the choice
/// stays the person's, kept on this device.
class ReasoningSettings extends ChangeNotifier {
  ReasoningSettings({
    SharedPreferencesAsync? prefs,
    this.breadcrumbs = Breadcrumbs.none,
  }) : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  /// The app's trail, for the toggle; a conversation window, the quick panel and
  /// a headless run have none (their engines carry no telemetry).
  final Breadcrumbs breadcrumbs;

  var _enabled = true;
  var _loaded = false;
  var _edits = 0;
  var _writing = false;
  Future<void> _lastWrite = Future.value();

  /// False until [load] has read the saved choice; [enabled] is the default
  /// until then.
  bool get loaded => _loaded;
  bool get enabled => _enabled;

  Future<void> load() async {
    final editsBefore = _edits;
    final saved = await readSaved(
      () => _prefs.getBool(_prefsKey),
      'the saved reasoning choice',
      ifUnreadable: true,
    );
    if (_edits == editsBefore) _enabled = saved ?? true;
    _loaded = true;
    notifyListeners();
  }

  /// The choice a send acts on: the saved value read now, so a switch flipped
  /// in another window reaches the next turn; a change whose write has not
  /// landed yet, and nothing saved yet, are [enabled]; a store that cannot be
  /// read is the same on default [load] uses.
  Future<bool> streamChoice() async {
    if (_writing) return _enabled;
    final saved = await readSaved(
      () => _prefs.getBool(_prefsKey),
      'the saved reasoning choice',
    );
    return saved ?? (_loaded ? _enabled : true);
  }

  Future<void> setEnabled(bool value) {
    if (value == _enabled && _loaded) return _lastWrite;
    _edits++;
    _enabled = value;
    _loaded = true;
    _writing = true;
    breadcrumbs('chat.reasoning.toggled', {'enabled': value});
    notifyListeners();
    return _lastWrite = _lastWrite
        .catchError((_) {})
        .then((_) => _prefs.setBool(_prefsKey, value))
        .whenComplete(() {
          // A later edit still waiting keeps the flag on its own write.
          if (_enabled == value) _writing = false;
        });
  }
}
