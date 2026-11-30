import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/chat/reasoning_settings.dart';
import 'package:hermes_app/src/chat/widgets/thread_sidebar.dart';
import 'package:hermes_app/src/settings/settings_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../widgetbook/catalog_auth.dart';
import '../support/test_localizations.dart';

/// A store whose writes land only when released, like a save still in flight.
class _SlowPrefs extends SharedPreferencesAsync {
  final _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<void> setBool(String key, bool value) async {
    await _gate.future;
    return super.setBool(key, value);
  }
}

Widget _app(Widget home, {TargetPlatform? platform}) => MaterialApp(
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: platform == null ? null : ThemeData(platform: platform),
  home: home,
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('a send uses the switch while its save is still landing', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'hermes.chat.stream_reasoning': true,
        });
    final prefs = _SlowPrefs();
    final settings = ReasoningSettings(prefs: prefs);
    await settings.load();
    expect(await settings.streamChoice(), isTrue);

    // The store still holds the old value until the write lands.
    final writing = settings.setEnabled(false);
    expect(await settings.streamChoice(), isFalse);

    prefs.release();
    await writing;
    expect(await settings.streamChoice(), isFalse);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('${platform.name}: the account menu opens the switch', (
      tester,
    ) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthController()),
            ChangeNotifierProvider(
              create: (_) => ReasoningSettings(prefs: SharedPreferencesAsync()),
            ),
          ],
          child: _app(
            const Scaffold(body: SizedBox(width: 300, child: AccountFooter())),
            platform: platform,
          ),
        ),
      );

      await tester.tap(find.byType(AccountFooter));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reasoning').last);
      await tester.pumpAndSettle();

      final row = find.byKey(const Key('stream-reasoning'));
      expect(row, findsOneWidget);
      expect(
        tester
            .widget<Switch>(
              find.descendant(of: row, matching: find.byType(Switch)),
            )
            .value,
        isTrue,
      );
    });
  }

  testWidgets('the catalog settings case carries the switch', (tester) async {
    await tester.pumpWidget(
      _app(
        withAppProviders(
          CatalogAuth(),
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

    expect(find.byKey(const Key('stream-reasoning')), findsOneWidget);
    expect(find.text('Stream reasoning'), findsOneWidget);
  });
}
