import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_preview.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_preview_host.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_viewer.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_index.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeHost implements ArtifactPreviewHost {
  _FakeHost({this.finish = true});

  final bool finish;
  VoidCallback? onReady;
  VoidCallback? onFailed;
  ValueChanged<Uri>? onExternalLink;
  String? document;
  var disposed = false;

  @override
  Widget build() => const SizedBox.expand(key: Key('fake-webview'));

  @override
  void load(
    String document, {
    required VoidCallback onReady,
    required VoidCallback onFailed,
    required ValueChanged<Uri> onExternalLink,
  }) {
    this.document = document;
    this.onReady = onReady;
    this.onFailed = onFailed;
    this.onExternalLink = onExternalLink;
    if (finish) {
      // The engine reports the page finish after the first frame.
      Future<void>.microtask(onReady);
    }
  }

  @override
  void dispose() => disposed = true;
}

Artifact _artifact() => const Artifact(
  kind: ArtifactKind.html,
  language: 'html',
  body: '<!DOCTYPE html><html><body><h1>Q3</h1></body></html>',
  title: 'Q3 revenue',
  lineCount: 4,
);

Future<void> _pumpPreview(
  WidgetTester tester,
  _FakeHost host, {
  VoidCallback? onFailed,
  Duration timeout = const Duration(seconds: 10),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHermesLightTheme(),
      home: Scaffold(
        body: ArtifactPreview(
          document: '<html></html>',
          hostFactory: () => host,
          onOpenLink: (_) {},
          onFailed: onFailed ?? () {},
          loadTimeout: timeout,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows the host and clears the spinner when the page finishes', (
    tester,
  ) async {
    final host = _FakeHost();
    await _pumpPreview(tester, host);
    expect(find.byKey(const Key('fake-webview')), findsOneWidget);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a main-frame failure is reported once', (tester) async {
    final host = _FakeHost(finish: false);
    var failures = 0;
    await _pumpPreview(tester, host, onFailed: () => failures++);
    host.onFailed!();
    host.onFailed!();
    await tester.pump();
    expect(failures, 1);
  });

  testWidgets('a page that never finishes times out', (tester) async {
    final host = _FakeHost(finish: false);
    var failures = 0;
    await _pumpPreview(
      tester,
      host,
      onFailed: () => failures++,
      timeout: const Duration(milliseconds: 20),
    );
    await tester.pump(const Duration(milliseconds: 40));
    expect(failures, 1);
  });

  testWidgets('unmounting destroys the host', (tester) async {
    final host = _FakeHost();
    await _pumpPreview(tester, host);
    await tester.pumpWidget(const SizedBox());
    expect(host.disposed, isTrue);
  });

  testWidgets('the viewer offers Preview on iOS and loads only on the tap', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final host = _FakeHost();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(),
        home: ArtifactViewer(
          versions: [_artifact()],
          initialIndex: 0,
          previewHostFactory: () => host,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(host.document, isNull);

    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();

    expect(host.document, isNotNull);
    expect(host.document, contains('Content-Security-Policy'));
    expect(host.document, contains('<h1>Q3</h1>'));
    expect(find.byKey(const Key('fake-webview')), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a code artifact is never put in a page', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final artifact = Artifact(
      kind: ArtifactKind.code,
      language: 'dart',
      body: List.filled(80, 'var a = 1;').join('\n'),
      title: null,
      lineCount: 80,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(),
        home: ArtifactViewer(
          versions: [artifact],
          initialIndex: 0,
          previewHostFactory: _FakeHost.new,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Preview'), findsNothing);
    expect(
      find.text('Only HTML and SVG artifacts can be previewed'),
      findsOneWidget,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the viewer offers Source only where preview is unsupported', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(),
        home: ArtifactViewer(
          versions: [_artifact()],
          initialIndex: 0,
          previewHostFactory: _FakeHost.new,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Preview'), findsNothing);
    expect(
      find.text("Preview isn't available on this platform"),
      findsOneWidget,
    );
    debugDefaultTargetPlatformOverride = null;
  });
}
