import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, BreadcrumbTrail;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_card.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_display.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_index.dart';
import 'package:hermes_app/src/chat/widgets/chat_text_message.dart';
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';

const _fence = '```';

String _page(int rows, {String title = 'Q3 revenue'}) =>
    '<!DOCTYPE html><html><head><title>$title</title></head><body>\n'
    '${List.filled(rows, '<p>row</p>').join('\n')}\n</body></html>';

Artifact _artifact({
  String? title = 'Q3 revenue',
  ArtifactKind kind = ArtifactKind.html,
}) => Artifact(
  kind: kind,
  language: 'html',
  body: _page(120),
  title: title,
  lineCount: 122,
);

void main() {
  test('a file name comes from the title and the kind', () {
    expect(artifactFileName(_artifact()), 'q3-revenue.html');
    expect(
      artifactFileName(_artifact(kind: ArtifactKind.svg)),
      'q3-revenue.svg',
    );
    expect(
      artifactFileName(_artifact(kind: ArtifactKind.code)),
      'q3-revenue.txt',
    );
    expect(artifactFileName(_artifact(title: null)), 'artifact.html');
    expect(
      artifactFileName(_artifact(title: '  Ünïcode / weird : name  ')),
      'n-code-weird-name.html',
    );
  });

  testWidgets('the card is one semantics node with only its facts', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(),
        builder: (context, child) => AppThemeScopes(child: child!),
        home: Scaffold(
          body: ArtifactCard(artifact: _artifact(), versions: [_artifact()]),
        ),
      ),
    );
    final node = tester.getSemantics(find.byType(ArtifactCard));
    expect(node.label, contains('Q3 revenue'));
    expect(node.label, contains('HTML'));
    expect(node.label, contains('122'));
    expect(node.label, isNot(contains('<html>')));
    handle.dispose();
  });

  testWidgets('telemetry carries the kind and nothing of the artifact', (
    tester,
  ) async {
    final trail = BreadcrumbTrail(capacity: 20);
    final events = <String, Map<String, Object>>{};
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Breadcrumbs>.value(value: Breadcrumbs.of(trail)),
          Provider<AppEventLogger>.value(
            value: (name, [attributes = const {}]) =>
                events[name] = Map.of(attributes),
          ),
        ],
        child: MaterialApp(
          theme: buildHermesLightTheme(),
          builder: (context, child) => AppThemeScopes(child: child!),
          home: Scaffold(
            body: ChatTextMessage(
              message: TextMessage(
                id: 'm1',
                authorId: 'agent',
                text: '$_fence html\n${_page(120)}\n$_fence',
              ),
              artifacts: true,
              textStyle: const TextStyle(),
              backgroundColor: const Color(0x00000000),
              borderRadius: BorderRadius.zero,
              padding: EdgeInsets.zero,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ArtifactCard));
    await tester.pumpAndSettle();

    final crumbs = trail.recent.map((c) => c.name).toList();
    expect(crumbs, contains('artifact.opened'));
    expect(crumbs, contains('artifact.source_opened'));

    await tester.tap(find.byIcon(Icons.copy).first);
    await tester.pumpAndSettle();
    expect(events['artifact.copied'], {'kind': 'html'});

    final recorded = [
      for (final crumb in trail.recent) ...{
        crumb.name,
        for (final value in crumb.attributes.values) '$value',
      },
      for (final entry in events.entries) ...{
        entry.key,
        for (final value in entry.value.values) '$value',
      },
    ].join('\n');
    expect(recorded, isNot(contains('Q3 revenue')));
    expect(recorded, isNot(contains('<html>')));
  });
}
