import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/widgets/grouped_form.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';

void main() {
  for (final platform in [TargetPlatform.macOS, TargetPlatform.iOS]) {
    testWidgets('a grouped text field draws no outline while focused on '
        '$platform', (tester) async {
      final theme = buildHermesLightTheme(platform: platform);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: GroupedSection(
              children: [
                GroupedTextFieldRow(label: 'Name', initialValue: 'writer'),
              ],
            ),
          ),
        ),
      );
      final field = tester.widget<TextField>(find.byType(TextField));
      // The border the field paints once it has focus: the InputDecorator
      // resolves a collapsed decoration through the theme, whose focus
      // outline is not meant for a row whose group already draws the edge. A
      // zero-width solid border is painted as a hairline, so the style is
      // checked, not only the width.
      final decoration = field.decoration!.applyDefaults(
        theme.inputDecorationTheme,
      );
      final focusedBorder = decoration.focusedBorder ?? decoration.border!;
      expect(focusedBorder.borderSide.style, BorderStyle.none);
      expect(focusedBorder.borderSide.width, 0);
      expect(decoration.filled, isFalse);
    });
  }
}
