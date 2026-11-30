import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/renderers/chat_file_tree.dart';
import 'package:hermes_app/src/chat/renderers/renderer_theme.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'renderer_host.dart';

void main() {
  test('the hairline is visible on a renderer panel in both themes', () {
    for (final theme in [buildHermesLightTheme(), buildHermesDarkTheme()]) {
      final scheme = theme.colorScheme;
      expect(
        rendererHairline(scheme),
        isNot(scheme.surfaceContainerHighest),
        reason: 'the panel fill is surfaceContainerHighest',
      );
    }
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('the file-tree panel draws the hairline ($brightness)', (
      tester,
    ) async {
      await tester.pumpWidget(
        rendererHost(
          const ChatFileTree(
            changes: [ChatFileChange(path: 'lib/a.dart', added: 1)],
          ),
          brightness: brightness,
        ),
      );
      final scheme = Theme.of(tester.element(find.byType(ChatFileTree)))
          .colorScheme;
      final boxes = tester.widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(ChatFileTree),
          matching: find.byType(DecoratedBox),
        ),
      );
      Color? border;
      for (final box in boxes) {
        final decoration = box.decoration;
        if (decoration is BoxDecoration && decoration.border is Border) {
          border = (decoration.border! as Border).top.color;
        }
      }
      expect(border, rendererHairline(scheme));
      expect(border, isNot(scheme.surfaceContainerHighest));
    });
  }
}
