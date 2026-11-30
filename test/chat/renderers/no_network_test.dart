import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/renderers/chat_chart.dart';
import 'package:hermes_app/src/chat/renderers/chat_file_tree.dart';
import 'package:hermes_app/src/chat/renderers/chat_mermaid.dart';
import 'package:material_ui/material_ui.dart';

import 'renderer_host.dart';

/// The renderers are local drawings: no request, no web view and no
/// JavaScript. The source scan catches a dependency that a widget test could
/// not see, and the build check catches an image widget.
void main() {
  test('the renderers fetch nothing and open no web view', () {
    final files = Directory('lib/src/chat/renderers')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    for (final file in files) {
      final code = stripDartComments(file.readAsStringSync());
      final banned = firstBannedString(code);
      expect(
        banned,
        isNull,
        reason:
            '${file.path} must stay presentational, but its code contains '
            '$banned',
      );
    }
  });

  test('the stripper keeps a banned string inside a string literal', () {
    const source = '''
// WebView and https://comment.invalid are only a comment.
final uri = Uri.parse('https://example.invalid');
final raw = r'// this is a literal';
''';
    final code = stripDartComments(source);
    expect(code, isNot(contains('WebView')));
    expect(code, isNot(contains('comment.invalid')));
    expect(code, contains('https://example.invalid'));
    expect(code, contains("r'// this is a literal'"));
    expect(firstBannedString(code), 'https://');
  });

  testWidgets('none of the renderers builds an image widget', (tester) async {
    await tester.pumpWidget(
      rendererHost(
        Column(
          children: const [
            ChatChart(
              kind: ChatChartKind.bar,
              series: [
                ChatChartSeries(label: 'Revenue', values: [1, 2]),
              ],
            ),
            ChatFileTree(
              changes: [ChatFileChange(path: 'lib/a.dart', added: 1)],
            ),
            ChatMermaid(source: 'flowchart TD\nA --> B'),
          ],
        ),
        width: 320,
        textScale: 2,
      ),
    );
    expect(find.byType(Image), findsNothing);
  });
}

const _bannedStrings = [
  'WebView',
  'webview',
  'Image.network',
  'NetworkImage',
  'http://',
  'https://',
  'dart:io',
];

String? firstBannedString(String source) {
  for (final banned in _bannedStrings) {
    if (source.contains(banned)) return banned;
  }
  return null;
}

/// Dart source with comments removed, strings left whole. A small scanner
/// instead of a regex: `//` inside `'https://…'` is part of the string and
/// must still be seen by the code scan.
String stripDartComments(String source) {
  final out = StringBuffer();
  var i = 0;
  var line = false;
  var block = false;
  var single = false;
  var double = false;
  var tripleSingle = false;
  var tripleDouble = false;
  var raw = false;
  while (i < source.length) {
    final ch = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (line) {
      if (ch == '\n') {
        line = false;
        out.write(ch);
      }
      i++;
      continue;
    }
    if (block) {
      if (ch == '*' && next == '/') {
        block = false;
        i += 2;
      } else {
        i++;
      }
      continue;
    }
    if (tripleSingle) {
      out.write(ch);
      if (ch == "'" &&
          next == "'" &&
          i + 2 < source.length &&
          source[i + 2] == "'") {
        out.write("''");
        i += 3;
        tripleSingle = false;
        raw = false;
      } else {
        i++;
      }
      continue;
    }
    if (tripleDouble) {
      out.write(ch);
      if (ch == '"' &&
          next == '"' &&
          i + 2 < source.length &&
          source[i + 2] == '"') {
        out.write('""');
        i += 3;
        tripleDouble = false;
        raw = false;
      } else {
        i++;
      }
      continue;
    }
    if (single) {
      out.write(ch);
      if (!raw && ch == r'\' && next.isNotEmpty) {
        out.write(next);
        i += 2;
        continue;
      }
      if (ch == "'") {
        single = false;
        raw = false;
      }
      i++;
      continue;
    }
    if (double) {
      out.write(ch);
      if (!raw && ch == r'\' && next.isNotEmpty) {
        out.write(next);
        i += 2;
        continue;
      }
      if (ch == '"') {
        double = false;
        raw = false;
      }
      i++;
      continue;
    }
    if (ch == '/' && next == '/') {
      line = true;
      i += 2;
      continue;
    }
    if (ch == '/' && next == '*') {
      block = true;
      i += 2;
      continue;
    }
    if (ch == 'r' && (next == "'" || next == '"')) {
      raw = true;
      out.write(ch);
      i++;
      continue;
    }
    if (ch == "'" &&
        next == "'" &&
        i + 2 < source.length &&
        source[i + 2] == "'") {
      tripleSingle = true;
      out.write("'''");
      i += 3;
      continue;
    }
    if (ch == '"' &&
        next == '"' &&
        i + 2 < source.length &&
        source[i + 2] == '"') {
      tripleDouble = true;
      out.write('"""');
      i += 3;
      continue;
    }
    if (ch == "'") {
      single = true;
      out.write(ch);
      i++;
      continue;
    }
    if (ch == '"') {
      double = true;
      out.write(ch);
      i++;
      continue;
    }
    out.write(ch);
    i++;
  }
  return out.toString();
}
