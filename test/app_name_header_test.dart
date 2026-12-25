import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/shell/shell_navigation.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/screenshot_recorder.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('the sidebar shows the whole app name on one line at 3x text '
        '(${platform.name})', (tester) async {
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
              builder: (context, child) => MediaQuery.withClampedTextScaling(
                minScaleFactor: 3,
                maxScaleFactor: 3,
                child: child!,
              ),
              home: const Scaffold(
                body: Align(
                  alignment: Alignment.centerLeft,
                  child: ShellSidebar(navigation: SizedBox.shrink()),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final name = find.text('Pocketwing');
      expect(tester.getRect(name).right, lessThanOrEqualTo(280));
      // Two lines at this size are more than 90 high.
      expect(tester.getSize(name).height, lessThan(90));
    });
  }
}
