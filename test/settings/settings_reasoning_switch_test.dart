import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/reasoning_settings.dart';
import 'package:hermes_app/src/settings/settings_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/test_localizations.dart';

void main() {
  late SharedPreferencesAsync prefs;
  late ReasoningSettings settings;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    prefs = SharedPreferencesAsync();
    settings = ReasoningSettings(prefs: prefs);
    await settings.load();
  });

  tearDown(() => settings.dispose());

  Future<void> openSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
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
  }

  Switch switchOf(WidgetTester tester) => tester.widget<Switch>(
    find.descendant(
      of: find.byKey(const Key('stream-reasoning')),
      matching: find.byType(Switch),
    ),
  );

  testWidgets('streams reasoning until the switch turns it off', (
    tester,
  ) async {
    await openSettings(tester);

    expect(find.text('Stream reasoning'), findsOneWidget);
    expect(switchOf(tester).value, isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pump();

    expect(settings.enabled, isFalse);
    expect(switchOf(tester).value, isFalse);
  });

  testWidgets('a saved opt-out shows when the settings open', (tester) async {
    unawaited(settings.setEnabled(false));
    await openSettings(tester);

    expect(switchOf(tester).value, isFalse);
  });
}
