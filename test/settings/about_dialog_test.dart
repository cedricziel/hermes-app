import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/settings/about_dialog.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../support/test_localizations.dart';

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Pocketwing',
      packageName: 'com.cedricziel.hermesApp',
      version: '0.1.31',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  testWidgets('shows the version and a way to report a bug', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AppAboutDialog(version: '0.1.31')),
    );

    expect(find.widgetWithText(GroupedRow, 'Version'), findsOneWidget);
    expect(find.text('0.1.31'), findsOneWidget);
    expect(find.text('Report a bug'), findsOneWidget);
  });

  testWidgets('says the app is independent, in English and German', (
    tester,
  ) async {
    for (final (locale, texts) in [
      (
        const Locale('en'),
        [
          'not affiliated with or endorsed by Nous Research',
          'works with a Hermes Agent server that you run yourself',
        ],
      ),
      (
        const Locale('de'),
        [
          'in keiner Verbindung zu Nous Research',
          'Hermes-Agent-Server, den du selbst betreibst',
        ],
      ),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AppAboutDialog(version: '0.1.31'),
        ),
      );
      await tester.pumpAndSettle();
      for (final text in texts) {
        expect(find.textContaining(text), findsOneWidget);
      }
    }
  });

  testWidgets('opens the licenses through its row', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AppAboutDialog(version: '0.1.31', onLicenses: () => opened++),
      ),
    );
    await tester.tap(find.byKey(const Key('about-licenses')));
    expect(opened, 1);
    expect(find.text('Open source licenses'), findsOneWidget);
  });

  testWidgets('without a callback the row opens Flutter\'s license page', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: AppAboutDialog(version: '0.1.31')),
    );
    await tester.tap(find.byKey(const Key('about-licenses')));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('reports a bug through the injected link opener', (tester) async {
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: AppAboutDialog(
          version: '0.1.31',
          openLink: (uri) async {
            opened = uri;
            return true;
          },
        ),
      ),
    );

    await tester.tap(find.text('Report a bug'));
    await tester.pump();

    expect(
      opened,
      Uri.parse('https://github.com/cedricziel/hermes-app/issues'),
    );
  });

  testWidgets('showAppAboutDialog opens it with the platform version', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showAppAboutDialog(context),
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('About'), findsOneWidget);
    expect(find.text('0.1.31'), findsOneWidget);
  });
}
