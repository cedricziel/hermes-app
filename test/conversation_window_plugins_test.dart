import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `MainFlutterWindow.swift` registers plugins in a conversation window's
/// engine by hand. A plugin added to the app must be sorted into one of the
/// two lists here, so none is left out of a window by accident or registered
/// in one where it does harm.
const _inConversationWindows = {
  'AudioSessionPlugin',
  'MediaKitLibsMacosAudioPlugin',
  'DesktopDropPlugin',
  'FilePickerPlugin',
  'FileSelectorPlugin',
  'OpenFilePlugin',
  'PasteboardPlugin',
  'SharedPreferencesPlugin',
  'UrlLauncherPlugin',
  // A conversation window can open an artifact's sandboxed preview.
  'WebViewFlutterPlugin',
};

/// Main engine only: notifications take the notification centre's delegate,
/// secure storage holds the tokens a window must never read,
/// macos_window_utils is bound to the main window, record and hermes_speech are
/// left out because a conversation window offers no voice input (the quick
/// panel adds them, see below), and the rest is unused in a conversation
/// window.
const _mainEngineOnly = {
  // "Open settings" sits in the notification settings, main window UI.
  'AppSettingsPlugin',
  // The Dock badge follows the main engine's snapshot.
  'AppBadgePlusPlugin',
  // Only the main engine opens hermes:// links; a window has no stream of them.
  'AppLinksMacosPlugin',
  // Files is not offered in a conversation window (see the Files page notes).
  'SharePlusMacosPlugin',
  'ConnectivityPlusPlugin',
  'DeviceInfoPlusMacosPlugin',
  'FlutterAppGroupDirectoryPlugin',
  'FlutterLocalNotificationsPlugin',
  'FlutterSecureStorageDarwinPlugin',
  'HermesSpeechPlugin',
  'LocalAuthPlugin',
  'MacOSWindowUtilsPlugin',
  'FPPPackageInfoPlusPlugin',
  'FlutterMultiWindowPlugin',
  'RecordDarwinPlugin',
  // Call audio (flutter_soloud) starts only in the main window's voice call;
  // a conversation window offers no call.
  'FlutterSoloudPlugin',
  // Background tasks belong to the main engine; a window schedules none.
  'WorkmanagerPlugin',
};

Set<String> _registered(String source) => {
  for (final match in RegExp(r'(\w+)\.register\(\s*with:').allMatches(source))
    match.group(1)!,
};

void main() {
  test('every app plugin is sorted for conversation windows', () {
    final generated = _registered(
      File('macos/Flutter/GeneratedPluginRegistrant.swift').readAsStringSync(),
    );

    final unsorted = generated
        .difference(_inConversationWindows)
        .difference(_mainEngineOnly);
    expect(unsorted, isEmpty, reason: 'sort new plugins into a list above');
  });

  test('conversation windows register exactly their list', () {
    final window = File('macos/Runner/MainFlutterWindow.swift')
        .readAsStringSync();
    final start = window.indexOf('func registerPlugins');
    final end = window.indexOf('\n  }', start);

    expect(_registered(window.substring(start, end)), _inConversationWindows);
  });

  test('the quick panel adds only the dictation plugins', () {
    final panel = File('macos/Runner/QuickPanel.swift').readAsStringSync();
    final start = panel.indexOf('func registerPlugins');
    final end = panel.indexOf('\n  }', start);

    expect(_registered(panel.substring(start, end)), {
      'RecordDarwinPlugin',
      'HermesSpeechPlugin',
    });
  });
}
