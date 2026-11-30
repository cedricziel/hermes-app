import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_preview.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_preview_host.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_viewer.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_index.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, BreadcrumbTrail;
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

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
  Future<void> load(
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
    return Future<void>.value();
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
      builder: (context, child) => AppThemeScopes(child: child!),
      home: Scaffold(
        body: ArtifactPreview(
          document: '<html></html>',
          host: host,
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

  testWidgets('a failed preview is reported with the kind and reason only', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final hosts = <_FakeHost>[];
    final events = <String, Map<String, Object>>{};
    final trail = BreadcrumbTrail(capacity: 10);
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
          home: ArtifactViewer(
            versions: [_artifact()],
            initialIndex: 0,
            previewHostFactory: () {
              final host = _FakeHost(finish: false);
              hosts.add(host);
              return host;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(hosts, hasLength(1));
    expect(hosts.single.document, isNotNull);

    hosts.single.onFailed!();
    await tester.pumpAndSettle();

    expect(events['artifact.preview.failed'], {
      'reason': 'load_error',
      'kind': 'html',
    });
    expect(find.text("Couldn't load the preview"), findsOneWidget);

    // Try again asks for a fresh host and records the request again.
    final before = trail.recent.length;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(hosts, hasLength(2));
    expect(hosts.last.document, isNotNull);
    expect(
      trail.recent.skip(before).map((c) => c.name),
      contains('artifact.preview_requested'),
    );
    expect(
      trail.recent.map((c) => c.name),
      contains('artifact.preview_requested'),
    );
    final recorded = [
      for (final entry in events.entries) ...{
        entry.key,
        for (final value in entry.value.values) '$value',
      },
    ].join('\n');
    expect(recorded, isNot(contains('Q3')));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a host that cannot be created falls back to Source', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(),
          builder: (context, child) => AppThemeScopes(child: child!),
          home: ArtifactViewer(
            versions: [_artifact()],
            initialIndex: 0,
            previewHostFactory: () => throw StateError('no web view'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't load the preview"), findsOneWidget);
      expect(
        find.text('Written by the model. Some content may not load.'),
        findsNothing,
      );
      expect(find.text('Source'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('leaving the foreground unloads the page at once', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final host = _FakeHost();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(),
          builder: (context, child) => AppThemeScopes(child: child!),
          home: ArtifactViewer(
            versions: [_artifact()],
            initialIndex: 0,
            previewHostFactory: () => host,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(host.disposed, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

      // No frame is scheduled in the background, so the host must be gone
      // before one would have run.
      expect(host.disposed, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Preview'), findsOneWidget);
    } finally {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a viewer can open on Preview for the catalog', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final host = _FakeHost();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(),
          builder: (context, child) => AppThemeScopes(child: child!),
          home: ArtifactViewer(
            versions: [_artifact()],
            initialIndex: 0,
            initiallyPreviewing: true,
            previewHostFactory: () => host,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(host.document, isNotNull);
      expect(find.byKey(const Key('fake-webview')), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('switching back to Source unloads the page', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final host = _FakeHost();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(),
          builder: (context, child) => AppThemeScopes(child: child!),
          home: ArtifactViewer(
            versions: [_artifact()],
            initialIndex: 0,
            previewHostFactory: () => host,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(host.disposed, isFalse);

      await tester.tap(find.text('Source'));
      await tester.pumpAndSettle();

      expect(host.disposed, isTrue);
      expect(find.byKey(const Key('fake-webview')), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('the viewer offers Preview on iOS and loads only on the tap', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final host = _FakeHost();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(),
        builder: (context, child) => AppThemeScopes(child: child!),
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
        builder: (context, child) => AppThemeScopes(child: child!),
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
        builder: (context, child) => AppThemeScopes(child: child!),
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
