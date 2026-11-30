import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/widgets/chat_composer.dart';
import 'package:hermes_app/src/widgets/composer_selector_chip.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import '../../support/test_localizations.dart';

Future<void> _pumpComposer(
  WidgetTester tester, {
  required TextEditingController controller,
  required VoidCallback onOpen,
  required VoidCallback onAttach,
  double width = 320,
  double scale = 2,
}) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: kTestLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildHermesLightTheme(platform: TargetPlatform.android),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: AppThemeScopes(child: app!),
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ChatComposer(
            controller: controller,
            onSend: (_) {},
            onAttach: onAttach,
            onOpenPromptLibrary: onOpen,
            onRemoveAttachment: (_) {},
            modelPill: const ComposerSelectorChip(
              label: 'deepseek-v4-pro · high',
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('the composer opens the prompt library', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var opened = 0;
    await _pumpComposer(
      tester,
      controller: controller,
      onOpen: () => opened++,
      onAttach: () {},
    );

    await tester.tap(find.byKey(const Key('composer-prompt-library')));
    expect(opened, 1);
  });

  testWidgets('the composer keeps its controls at 320 points and 2x text', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'A draft');
    addTearDown(controller.dispose);
    final semantics = tester.ensureSemantics();

    await _pumpComposer(
      tester,
      controller: controller,
      onOpen: () {},
      onAttach: () {},
    );

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('composer-prompt-library')), findsOneWidget);
    expect(find.bySemanticsLabel('Add attachment'), findsOneWidget);
    expect(find.bySemanticsLabel('Prompt library'), findsOneWidget);
    semantics.dispose();
  });
}
