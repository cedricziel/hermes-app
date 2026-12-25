import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _name = 'Pocketwing';

String _plist(String path, String key) =>
    RegExp('<key>$key</key>\\s*<string>([^<]*)</string>')
        .firstMatch(File(path).readAsStringSync())!
        .group(1)!;

String _first(String path, String pattern) =>
    RegExp(pattern).firstMatch(File(path).readAsStringSync())!.group(1)!;

void main() {
  test('every platform shows the same app name', () {
    final shown = {
      for (final path in [
        'ios/Runner/Info.plist',
        'ios/ShareExtension/Info.plist',
        'ios/HermesLiveActivity/Info.plist',
        'ios/HermesComplication/Info.plist',
        'macos/Runner/Info.plist',
        'macos/ShareExtension/Info.plist',
      ])
        path: _plist(path, 'CFBundleDisplayName'),
      'iOS CFBundleName': _plist('ios/Runner/Info.plist', 'CFBundleName'),
      'macOS product': _first(
        'macos/Runner/Configs/AppInfo.xcconfig',
        r'PRODUCT_NAME = (.*)',
      ),
      'Android': _first(
        'android/app/src/main/AndroidManifest.xml',
        'android:label="([^"]*)"',
      ),
      'Windows title': _first('windows/runner/main.cpp', r'Create\(L"([^"]*)"'),
      'Linux title': _first(
        'linux/runner/my_application.cc',
        r'gtk_window_set_title\(window, "([^"]*)"',
      ),
      'Linux desktop entry': _first(
        'scripts/package-linux.sh',
        r'\nName=(.*)\n',
      ),
      'App Store': File('fastlane/metadata/en-US/name.txt')
          .readAsStringSync()
          .trim(),
      for (final (i, match)
          in RegExp(r'INFOPLIST_KEY_CFBundleDisplayName = (.*);')
              .allMatches(
                File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
              )
              .indexed)
        'Watch $i': match.group(1)!,
    };
    expect(shown, {for (final key in shown.keys) key: _name});
    expect(shown.keys.where((key) => key.startsWith('Watch')), hasLength(3));
  });

  // path_provider and flutter_secure_storage build
  // %APPDATA%\<CompanyName>\<ProductName> from these, so a rename would sign
  // the user out and lose their settings.
  test('the Windows data folder keeps its name', () {
    const rc = 'windows/runner/Runner.rc';
    expect(_first(rc, r'"CompanyName", "([^"]*)"'), 'com.cedricziel');
    expect(_first(rc, r'"ProductName", "([^"]*)"'), 'Hermes');
  });

  test('the store listing carries the non-affiliation statement', () {
    expect(
      File('fastlane/metadata/en-US/description.txt').readAsStringSync(),
      contains(
        'This is an independent app. It is not affiliated with or endorsed by '
        'Nous Research. It works with a Hermes Agent server that you run '
        'yourself.',
      ),
    );
  });
}
