import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../settings/report_unreadable_prefs.dart';
import '../telemetry/breadcrumbs.dart';

const _prefsKey = 'hermes.chat.stream_reasoning';

/// Whether the app asks Hermes to stream the model's reasoning for the turns it
/// runs. On by default, as Hermes' own display default is: the reply then shows
/// its reasoning as it arrives, in a folded block above the answer.
///
/// The choice is the app's, not the server's: it goes out with each send as the
/// session's own `show_reasoning` flag, so a profile that hides reasoning still
/// streams it to this app when the switch is on, and a profile that shows it
/// keeps it out of this app's replies when the switch is off.
class ReasoningSettings extends ChangeNotifier {
  ReasoningSettings({
    SharedPreferencesAsync? prefs,
    this.breadcrumbs = Breadcrumbs.none,
  }) : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;
  final Breadcrumbs breadcrumbs;

  var _enabled = true;
  var _loaded = false;
  var _edits = 0;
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

  Future<void> setEnabled(bool value) {
    if (value == _enabled && _loaded) return _lastWrite;
    _edits++;
    _enabled = value;
    _loaded = true;
    breadcrumbs('chat.reasoning.toggled', {'enabled': value});
    notifyListeners();
    return _lastWrite = _lastWrite
        .catchError((_) {})
        .then((_) => _prefs.setBool(_prefsKey, value));
  }
}
