import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/widgets/message_actions.dart';
import 'package:hermes_app/src/chat/widgets/reasoning_block.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_group.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

Future<void> _pump(
  WidgetTester tester,
  TargetPlatform platform,
  Widget child,
) => tester.pumpWidget(
  MaterialApp(
    theme: buildHermesLightTheme(platform: platform),
    builder: (_, child) => AppThemeScopes(child: child!),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 320, child: child),
      ),
    ),
  ),
);

Size _sizeOf(WidgetTester tester, Finder finder) =>
    tester.getSize(finder.first);

Finder _button(String label) => find.ancestor(
  of: find.bySemanticsLabel(label),
  matching: find.byType(IconButton),
);

void main() {
  const group = [
    ToolCall(name: 'terminal', summary: 'ls'),
    ToolCall(name: 'read_file', summary: 'a.dart'),
  ];
  const single = [ToolCall(name: 'terminal', summary: 'ls', result: 'a')];

  testWidgets('on iOS the copy and retry actions are 44 points', (
    tester,
  ) async {
    await _pump(
      tester,
      TargetPlatform.iOS,
      MessageActions(text: 'hi', onRetry: () {}),
    );

    for (final label in ['Copy', 'Try again']) {
      final size = _sizeOf(tester, _button(label));
      expect(size.width, greaterThanOrEqualTo(44), reason: label);
      expect(size.height, greaterThanOrEqualTo(44), reason: label);
    }
  });

  testWidgets('on iOS the reasoning toggle is 44 points tall', (tester) async {
    await _pump(
      tester,
      TargetPlatform.iOS,
      const ReasoningBlock(text: 'because'),
    );

    expect(
      _sizeOf(tester, find.byType(InkWell)).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('on iOS the tool group toggle is 44 points tall', (tester) async {
    await _pump(tester, TargetPlatform.iOS, const ToolCallGroup(calls: group));

    expect(
      _sizeOf(tester, find.byType(InkWell)).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('on iOS the tool call header is 44 points tall', (tester) async {
    await _pump(tester, TargetPlatform.iOS, const ToolCallGroup(calls: single));

    expect(
      _sizeOf(tester, find.byType(ListTile)).height,
      greaterThanOrEqualTo(44),
    );
  });

  for (final platform in [TargetPlatform.macOS, TargetPlatform.linux]) {
    testWidgets('on $platform the controls keep their compact desktop sizes', (
      tester,
    ) async {
      await _pump(
        tester,
        platform,
        Column(
          children: [
            MessageActions(text: 'hi', onRetry: () {}),
            const ReasoningBlock(text: 'because'),
            const ToolCallGroup(calls: group),
            const ToolCallGroup(calls: single),
          ],
        ),
      );

      expect(_sizeOf(tester, _button('Copy')), const Size(24, 24));
      expect(_sizeOf(tester, find.byType(ReasoningBlock)).height, lessThan(44));
      expect(_sizeOf(tester, find.byType(ListTile)).height, 36);
    });
  }

  testWidgets(
    'on Android the message actions are 48 and the headers keep their size',
    (tester) async {
      await _pump(
        tester,
        TargetPlatform.android,
        Column(
          children: [
            MessageActions(text: 'hi', onRetry: () {}),
            const ReasoningBlock(text: 'because'),
            const ToolCallGroup(calls: single),
          ],
        ),
      );

      expect(_sizeOf(tester, _button('Copy')), const Size(48, 48));
      // Only the message actions grow on Android; the reasoning toggle and
      // the tool call header keep their compact sizes.
      expect(_sizeOf(tester, find.byType(ReasoningBlock)).height, 27);
      expect(_sizeOf(tester, find.byType(ListTile)).height, 36);
    },
  );
}
