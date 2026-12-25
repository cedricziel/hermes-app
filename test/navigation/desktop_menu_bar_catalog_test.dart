import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

import '../../widgetbook/desktop_menu_bar_use_cases.dart';
import '../support/test_localizations.dart';

/// The catalog's desktop menu bar use cases open the menu they name. They used
/// to pass a position into `desktopMenus`, so adding the Edit menu shifted
/// every one of them by a place while the names stayed.
void main() {
  WidgetbookComponent barComponent() =>
      ((desktopMenuBarNode() as WidgetbookFolder).children!.first)
          as WidgetbookComponent;

  WidgetbookUseCase useCase(String name) =>
      barComponent().useCases.firstWhere((case_) => case_.name == name);

  Future<void> pump(WidgetTester tester, String name) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildHermesLightTheme(platform: TargetPlatform.windows),
        home: Builder(builder: useCase(name).builder),
      ),
    );
    await tester.pumpAndSettle();
  }

  MenuItemButton item(WidgetTester tester, String label) =>
      tester.widget<MenuItemButton>(
        find
            .ancestor(
              of: find.text(label),
              matching: find.byType(MenuItemButton),
            )
            .first,
      );

  for (final (name, label) in [
    ('File open', 'New Chat'),
    ('Edit open', 'Find in Conversation…'),
    ('View open', 'Show Files'),
    ('Chat open', 'Pin'),
    ('Help open', 'Pocketwing Help'),
  ]) {
    testWidgets('"$name" opens the menu that holds $label', (tester) async {
      await pump(tester, name);
      expect(find.text(label), findsOneWidget);
    });
  }

  testWidgets('the Edit use case offers Find in Conversation enabled', (
    tester,
  ) async {
    await pump(tester, 'Edit open');
    expect(item(tester, 'Find in Conversation…').onPressed, isNotNull);
  });

  testWidgets('the disabled-items use case opens Chat with its items off', (
    tester,
  ) async {
    await pump(tester, 'Chat open, no chat on screen (disabled items)');
    expect(find.text('Pin'), findsOneWidget);
    expect(item(tester, 'Pin').onPressed, isNull);
    expect(item(tester, 'Find…').onPressed, isNull);
  });

  testWidgets('the nothing-offered use case opens View, all items off', (
    tester,
  ) async {
    await pump(tester, 'View open, nothing offered (all disabled)');
    expect(item(tester, 'Show Files').onPressed, isNull);
  });
}
