import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_index.dart';

/// The scanner has to see the same fences the renderer hands to its
/// `codeBuilder`, or a card would show text that is not in the message. The
/// runtime check protects the reader; this keeps the two in step.
Future<List<String>> _rendererBlocks(WidgetTester tester, String data) async {
  final seen = <String>[];
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: GptMarkdown(
        data,
        codeBuilder: (context, name, code, closed) {
          seen.add(code);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return seen;
}

void main() {
  final corpus = <String, String>{
    'plain fence': 'text\n```dart\nvar a = 1;\n```\n',
    'tilde fence': 'text\n~~~js\nlet a = 1;\n~~~\n',
    'no language': '```\nhello\n```\n',
    'two fences': '```dart\na\n```\ntext\n~~~py\nb\n~~~\n',
    'unterminated': 'text\n```dart\na\nb\n',
    'nested backticks': '````md\n```dart\nx\n```\n````\n',
    'CRLF': 'text\r\n```dart\r\na\r\n```\r\n',
    'indented three': 'text\n   ```dart\n   a\n   ```\n',
    'trailing text': '```dart\na\n```\nafter\n',
  };

  for (final entry in corpus.entries) {
    testWidgets('scanner matches the renderer: ${entry.key}', (tester) async {
      final rendered = await _rendererBlocks(tester, entry.value);
      final scanned = scanFencedBlocks(entry.value).map((b) => b.body).toList();
      expect(scanned, rendered);
    });
  }
}
