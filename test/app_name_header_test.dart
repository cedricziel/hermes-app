import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/app_lock/app_lock_gate.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/chat/widgets/thread_sidebar.dart';
import 'package:hermes_app/src/settings/settings_dialog.dart';
import 'package:hermes_app/src/shell/shell_navigation.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fake_device_authenticator.dart';
import 'support/screenshot_recorder.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  final sidebars = <String, Widget>{
    'shell': const ShellSidebar(navigation: SizedBox.shrink()),
    'chat': SizedBox(
      width: 280,
      child: ThreadSidebar(
        threads: const [],
        selectedId: null,
        onSelect: (_) {},
        onNewThread: () {},
      ),
    ),
  };
  for (final MapEntry(key: name, value: sidebar) in sidebars.entries) {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets(
        'the $name sidebar shows the whole app name on one line at 3x text '
        '(${platform.name})',
        (tester) async {
          final rec = ScreenshotRecorder('app-name-header');
          await rec.start(tester, phoneSize);
          final auth = AuthController();
          addTearDown(auth.dispose);
          await tester.pumpWidget(
            rec.frame(
              ChangeNotifierProvider<AuthController>.value(
                value: auth,
                child: MaterialApp(
                  theme: withScreenshotFont(
                    buildHermesLightTheme(platform: platform),
                  ),
                  builder: (context, child) =>
                      MediaQuery.withClampedTextScaling(
                        minScaleFactor: 3,
                        maxScaleFactor: 3,
                        child: child!,
                      ),
                  home: Scaffold(
                    body: Align(
                      alignment: Alignment.centerLeft,
                      child: sidebar,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(tester.takeException(), isNull);
          final title = find.text('Pocketwing');
          expect(tester.getRect(title).right, lessThanOrEqualTo(280));
          // Two lines at this size are more than 90 high.
          expect(tester.getSize(title).height, lessThan(90));
        },
      );
    }
  }

  Widget at(double scale, Widget home) => MaterialApp(
    theme: withScreenshotFont(
      buildHermesLightTheme(platform: TargetPlatform.iOS),
    ),
    builder: (context, child) => MediaQuery.withClampedTextScaling(
      minScaleFactor: scale,
      maxScaleFactor: scale,
      child: child!,
    ),
    home: home,
  );

  testWidgets('the settings row shows "About Pocketwing" whole at 2x text', (
    tester,
  ) async {
    final rec = ScreenshotRecorder('app-name-header');
    await rec.start(tester, phoneSize);
    await tester.pumpWidget(
      rec.frame(
        at(
          2,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showSettingsDialog(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('setting-about'));
    await tester.ensureVisible(row);
    final title = tester.renderObject<RenderParagraph>(
      find.descendant(of: row, matching: find.byType(RichText)).first,
    );
    expect(title.text.toPlainText(), contains('About Pocketwing'));
    expect(title.didExceedMaxLines, isFalse);
  });

  testWidgets('the lock screen centres its text at 3x', (tester) async {
    final rec = ScreenshotRecorder('app-name-header');
    await rec.start(tester, phoneSize);
    final authenticator = FakeDeviceAuthenticator();
    final before = AppLockController(authenticator: authenticator);
    addTearDown(before.dispose);
    await before.load();
    await before.setEnabled(true);
    authenticator.succeeds = false;
    final lock = AppLockController(authenticator: authenticator);
    addTearDown(lock.dispose);
    await lock.load();
    await tester.pumpWidget(
      rec.frame(
        ChangeNotifierProvider<AppLockController>.value(
          value: lock,
          child: at(3, const AppLockGate(child: SizedBox.expand())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final text = find.text('Pocketwing is locked');
    final rect = tester.getRect(text);
    expect(rect.left, greaterThanOrEqualTo(16));
    expect(rect.center.dx, moreOrLessEquals(phoneSize.width / 2));
    expect(tester.widget<Text>(text).textAlign, TextAlign.center);
  });
}
