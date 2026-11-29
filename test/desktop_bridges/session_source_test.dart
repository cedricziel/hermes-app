import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/api/session_source.dart';

void main() {
  test('desktop platforms use the desktop surface', () {
    for (final platform in [
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      expect(gatewaySessionSourceFor(platform), desktopGatewaySessionSource);
    }
  });

  test('mobile platforms keep the app label', () {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      expect(gatewaySessionSourceFor(platform), gatewaySessionSource);
    }
  });

  test('the current platform is used when none is given', () {
    expect(
      gatewaySessionSourceFor(),
      gatewaySessionSourceFor(defaultTargetPlatform),
    );
  });
}
