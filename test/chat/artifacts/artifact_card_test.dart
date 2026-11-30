import 'package:flutter/semantics.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_card.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_index.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_viewer.dart';
import 'package:hermes_app/src/chat/widgets/chat_text_message.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:hermes_app/src/widgets/hermes_code_block.dart';
import 'package:material_ui/material_ui.dart';

const _fence = '```';

String _page(int rows, {String title = 'Dashboard'}) =>
    '<!DOCTYPE html><html><head><title>$title</title></head><body>\n'
    '${List.filled(rows, '<p>row</p>').join('\n')}\n</body></html>';

Future<void> _pump(
  WidgetTester tester,
  String text, {
  bool artifacts = true,
  double width = 700,
}) async {
  tester.view.physicalSize = Size(width, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHermesLightTheme(),
      builder: (context, child) => AppThemeScopes(child: child!),
      home: Scaffold(
        body: Builder(
          builder: (context) => SingleChildScrollView(
            child: ChatTextMessage(
              message: TextMessage(id: 'm1', authorId: 'agent', text: text),
              artifacts: artifacts,
              textStyle: Theme.of(context).textTheme.bodyMedium!,
              backgroundColor: const Color(0x00000000),
              borderRadius: BorderRadius.zero,
              padding: EdgeInsets.zero,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _artifactFence(int rows, {String title = 'Dashboard'}) =>
    '$_fence html\n${_page(rows, title: title)}\n$_fence';

void main() {
  testWidgets('a long HTML fence becomes a card, not code', (tester) async {
    await _pump(tester, _artifactFence(120));
    expect(find.byType(ArtifactCard), findsOneWidget);
    expect(find.byType(HermesCodeBlock), findsNothing);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.textContaining('HTML'), findsOneWidget);
  });

  testWidgets('a synonym language is not repeated next to the kind', (
    tester,
  ) async {
    final html = _page(120);
    await _pump(tester, '$_fence htm\n$html\n$_fence');
    expect(find.textContaining('HTML ·'), findsOneWidget);
    expect(find.textContaining('HTM ·'), findsNothing);
  });

  testWidgets('a small fence stays code', (tester) async {
    await _pump(tester, _artifactFence(8));
    expect(find.byType(ArtifactCard), findsNothing);
    expect(find.byType(HermesCodeBlock), findsOneWidget);
  });

  testWidgets('a user message keeps its fence as code', (tester) async {
    await _pump(tester, _artifactFence(120), artifacts: false);
    expect(find.byType(ArtifactCard), findsNothing);
    expect(find.byType(HermesCodeBlock), findsOneWidget);
  });

  testWidgets('tapping the card opens the viewer at its source', (
    tester,
  ) async {
    await _pump(tester, _artifactFence(120));
    await tester.tap(find.byType(ArtifactCard));
    await tester.pumpAndSettle();
    expect(find.byType(ArtifactViewer), findsOneWidget);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.byIcon(Icons.copy), findsOneWidget);
  });

  testWidgets('three same-titled artifacts are three versions', (tester) async {
    final text = [
      _artifactFence(120),
      _artifactFence(130),
      _artifactFence(140),
    ].join('\n\n');
    await _pump(tester, text);
    expect(find.byType(ArtifactCard), findsNWidgets(3));
    await tester.tap(find.byType(ArtifactCard).last);
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);
  });

  testWidgets('an open fence stays code, even when it is long', (tester) async {
    final text = '$_fence html\n${_page(140)}\n'; // never closed
    await _pump(tester, text);
    expect(find.byType(ArtifactCard), findsNothing);
    expect(find.byType(HermesCodeBlock), findsOneWidget);
  });

  testWidgets('the card is a button a screen reader can activate', (
    tester,
  ) async {
    await _pump(tester, _artifactFence(120));
    final data = tester
        .getSemantics(find.byType(ArtifactCard))
        .getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hint, isNotEmpty);
  });

  testWidgets('a code artifact is a card and is not coloured', (tester) async {
    final text =
        '$_fence dart\n${List.filled(80, 'var a = 1;').join('\n')}\n$_fence';
    await _pump(tester, text);
    final index = ArtifactIndex.scan(text);
    final block = scanFencedBlocks(text).single;
    expect(index.artifactFor(block.body)?.kind, ArtifactKind.code);
    expect(find.byType(ArtifactCard), findsOneWidget);
    expect(find.byType(HermesCodeBlock), findsNothing);
  });
}
