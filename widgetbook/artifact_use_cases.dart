import 'package:hermes_app/src/chat/artifacts/artifact_card.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_index.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_viewer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

import 'frame.dart';

const _page = '''<!DOCTYPE html>
<html>
  <head><title>Q3 revenue</title></head>
  <body>
    <canvas id="chart"></canvas>
  </body>
</html>''';

Artifact _artifact({
  ArtifactKind kind = ArtifactKind.html,
  String language = 'html',
  String? title = 'Q3 revenue',
  int lineCount = 120,
  String body = _page,
}) => Artifact(
  kind: kind,
  language: language,
  body: body,
  title: title,
  lineCount: lineCount,
);

WidgetbookNode artifactNode() => WidgetbookFolder(
  name: 'Artifacts',
  children: [
    WidgetbookComponent(
      name: 'Artifact card',
      useCases: [
        WidgetbookUseCase(
          name: 'HTML with a title',
          builder: (_) => frame(const _CardDemo()),
        ),
        WidgetbookUseCase(
          name: 'Title from an untitled page',
          builder: (_) => frame(
            ArtifactCard(
              artifact: _artifact(title: null),
              versions: [_artifact(title: null)],
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Very long title',
          builder: (_) => frame(
            ArtifactCard(
              artifact: _artifact(
                title:
                    'Quarterly revenue by region, product line and channel, '
                    'rolling twelve months',
              ),
              versions: [_artifact()],
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Code artifact',
          builder: (_) => frame(
            ArtifactCard(
              artifact: _artifact(
                kind: ArtifactKind.code,
                language: 'dart',
                title: 'dashboard.dart',
                lineCount: 84,
              ),
              versions: [
                _artifact(
                  kind: ArtifactKind.code,
                  language: 'dart',
                  title: 'dashboard.dart',
                  lineCount: 84,
                ),
              ],
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Three versions in one reply',
          builder: (_) => frame(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++)
                  Builder(
                    builder: (_) {
                      final versions = _versions();
                      return ArtifactCard(
                        artifact: versions[i],
                        versions: versions,
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Artifact viewer',
      useCases: [
        WidgetbookUseCase(
          name: 'Source',
          builder: (_) =>
              ArtifactViewer(versions: [_artifact()], initialIndex: 0),
        ),
        WidgetbookUseCase(
          name: 'Long source',
          builder: (_) => ArtifactViewer(
            versions: [
              _artifact(
                body: List.filled(200, 'const row = [1, 2, 3];').join('\n'),
                language: 'dart',
                kind: ArtifactKind.code,
                lineCount: 200,
              ),
            ],
            initialIndex: 0,
          ),
        ),
        WidgetbookUseCase(
          name: 'Version 2 of 3',
          builder: (_) => ArtifactViewer(
            versions: [for (var i = 0; i < 3; i++) _artifact()],
            initialIndex: 1,
          ),
        ),
      ],
    ),
  ],
);

List<Artifact> _versions() => [
  for (var i = 0; i < 3; i++)
    _artifact(
      body: '<!DOCTYPE html><html><body><p>v${i + 1}</p></body></html>',
    ),
];

class _CardDemo extends StatelessWidget {
  const _CardDemo();

  @override
  Widget build(BuildContext context) =>
      ArtifactCard(artifact: _artifact(), versions: [_artifact()]);
}
