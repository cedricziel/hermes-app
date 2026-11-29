import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_new_board_dialog.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';

import 'support/test_localizations.dart';

void main() {
  // The error sits under a field in a 390 pt dialog, so the phone width and a
  // large text size are where a capped line count would cut it.
  for (final (locale, message) in [
    (
      const Locale('en'),
      "Use a shorter name: the board's short name can be at most "
          '64 characters.',
    ),
    (
      const Locale('de'),
      'Verwende einen kürzeren Namen: Der Kurzname des Boards darf höchstens '
          '64 Zeichen lang sein.',
    ),
  ]) {
    testWidgets('the too-long error shows in full at 390 pt and 3x, '
        '${locale.languageCode}', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          theme: buildHermesLightTheme(platform: TargetPlatform.iOS),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(3)),
            child: child!,
          ),
          home: const Scaffold(
            body: KanbanNewBoardDialog(initialName: _sixtyFive),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final element = tester.element(find.text(message));
      expect(MediaQuery.textScalerOf(element).scale(10), 30);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(message),
      );

      // The paragraph took the room the whole message needs at that width.
      final painter = TextPainter(
        text: paragraph.text,
        textDirection: paragraph.textDirection,
        textScaler: MediaQuery.textScalerOf(element),
        locale: Localizations.maybeLocaleOf(element),
      )..layout(maxWidth: paragraph.size.width);
      addTearDown(painter.dispose);
      expect(painter.didExceedMaxLines, isFalse);
      expect(paragraph.size.height, greaterThanOrEqualTo(painter.height - 1));
    });
  }
}

const _sixtyFive =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
