import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/desktop_bridges/window_below.dart';

/// The Dart decline compares [kMainWindowNotOnScreenCode], so the literal the
/// Swift bridge sends must be the same one. A rename on either side would
/// silently turn a hidden main window into a result error with metadata.
void main() {
  test('the native hidden-window marker matches the Dart code', () {
    final swift = File('macos/Runner/MainFlutterWindow.swift')
        .readAsStringSync();

    expect(
      swift,
      contains('"code": "$kMainWindowNotOnScreenCode"'),
      reason:
          'macos/Runner/MainFlutterWindow.swift must send '
          'kMainWindowNotOnScreenCode ($kMainWindowNotOnScreenCode); the app '
          'declines on that code, never on the message',
    );
  });
}
