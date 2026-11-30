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
      final source = file
          .readAsStringSync()
          .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
          .replaceAll(RegExp(r'//[^\n]*'), '');
      for (final banned in [
        'WebView',
        'webview',
        'Image.network',
        'NetworkImage',
        'http://',
        'https://',
        'dart:io',
      ]) {
        expect(
          source.contains(banned),
          isFalse,
          reason: '${file.path} must stay presentational, but contains $banned',
        );
      }
    }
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
