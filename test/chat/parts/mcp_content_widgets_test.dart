import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_otel/flutter_otel.dart' show BreadcrumbTrail;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/generated/app_localizations.dart';
import 'package:hermes_app/src/chat/parts/mcp/mcp_content.dart';
import 'package:hermes_app/src/chat/parts/mcp/widgets/mcp_app_card.dart';
import 'package:hermes_app/src/chat/parts/mcp/widgets/mcp_content_view.dart';
import 'package:hermes_app/src/chat/parts/mcp/widgets/mcp_resource_card.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_preview.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_viewer.dart';
import 'package:hermes_app/src/chat/widgets/tool_image_tile.dart';
import 'package:hermes_app/src/chat/widgets/tool_value_view.dart';
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:hermes_app/src/widgets/hermes_code_block.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../support/mcp_fixtures.dart';
import '../../support/test_localizations.dart';

Widget _host(
  Widget child, {
  Locale locale = const Locale('en'),
  Breadcrumbs? breadcrumbs,
  double width = 360,
  double textScale = 1,
}) {
  final app = MaterialApp(
    theme: buildHermesLightTheme(),
    builder: (_, child) => AppThemeScopes(child: child!),
    locale: locale,
    localizationsDelegates: kTestLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
  return breadcrumbs == null
      ? app
      : Provider<Breadcrumbs>.value(value: breadcrumbs, child: app);
}

McpContentResult _result(
  List<McpContentItem> items, {
  int omitted = 0,
  bool isError = false,
}) => McpContentResult(items: items, omitted: omitted, isError: isError);

/// Fails the test if anything asks for a network client.
class _NoNetwork {
  var clients = 0;
}

Future<void> _withoutNetwork(_NoNetwork probe, Future<void> Function() body) =>
    HttpOverrides.runZoned(
      body,
      createHttpClient: (context) {
        probe.clients++;
        throw StateError('a network request');
      },
    );

void main() {
  testWidgets('draws text as text, never as Markdown', (tester) async {
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([const McpTextItem('**bold** <b>x</b>')]),
        ),
      ),
    );

    expect(find.text('**bold** <b>x</b>'), findsOneWidget);
  });

  testWidgets('paints a lone surrogate instead of throwing', (tester) async {
    await tester.pumpWidget(
      _host(McpContentView(result: _result([const McpTextItem('a \ud800 b')]))),
    );

    expect(tester.takeException(), isNull);
    expect(find.textContaining('a \uFFFD b'), findsOneWidget);
  });

  testWidgets('an inline image is memory-backed and makes no request', (
    tester,
  ) async {
    final probe = _NoNetwork();
    await _withoutNetwork(probe, () async {
      await tester.pumpWidget(
        _host(
          McpContentView(
            result: _result([
              McpImageItem(data: mcpOnePixelPngBase64, mimeType: 'image/png'),
            ]),
          ),
        ),
      );
      await tester.pump();
    });

    expect(probe.clients, 0);
    expect(find.byType(ToolImageTile), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<ResizeImage>());
    expect((image.image as ResizeImage).imageProvider, isA<MemoryImage>());
  });

  testWidgets('an image that cannot be decoded shows a couldn\'t-load note', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([
            const McpImageItem(data: 'not base64 !!!', mimeType: 'image/png'),
          ]),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text("Couldn't load"), findsOneWidget);
    expect(find.byType(ToolImageTile), findsNothing);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('records the breadcrumb once per result, not per mount', (
    tester,
  ) async {
    final trail = BreadcrumbTrail();
    final result = _result([const McpTextItem('Once')]);

    await tester.pumpWidget(
      _host(McpContentView(result: result), breadcrumbs: Breadcrumbs.of(trail)),
    );
    await tester.pump();
    await tester.pumpWidget(
      _host(const SizedBox(), breadcrumbs: Breadcrumbs.of(trail)),
    );
    await tester.pumpWidget(
      _host(McpContentView(result: result), breadcrumbs: Breadcrumbs.of(trail)),
    );
    await tester.pump();

    expect(trail.recent, hasLength(1));
  });

  testWidgets('a 30 MP image draws the note and is not counted', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([
            McpImageItem(
              data: mcpPngHeaderBase64(6000, 5000),
              mimeType: 'image/png',
            ),
          ]),
        ),
      ),
    );

    expect(find.text("Couldn't load"), findsOneWidget);
    expect(find.textContaining('not shown'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(r"^image 1 of 1\. Couldn't load$")),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r"^Couldn't load$")), findsNothing);
    semantics.dispose();
  });

  testWidgets('a JSON resource uses the existing JSON body', (tester) async {
    await tester.pumpWidget(
      _host(
        McpContentView(result: _result([const McpJsonItem('{\n  "a": 1\n}')])),
      ),
    );

    expect(find.byType(ToolValuePanel), findsOneWidget);
    expect(find.text('JSON'), findsWidgets);
  });

  testWidgets('a ui resource is a copy-only card with its note', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([
            const McpResourceItem(
              uri: 'ui://checkout/cart',
              mimeType: 'text/html',
            ),
          ]),
        ),
      ),
    );

    expect(find.byType(McpResourceCard), findsOneWidget);
    expect(find.text('ui://checkout/cart'), findsOneWidget);
    expect(
      find.text(
        'This resource can\'t be loaded here. Its address can be copied.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(ToolValueCopyButton));
    await tester.pump();
    expect(copied, 'ui://checkout/cart');
  });

  testWidgets('a resource card never shows or copies credentials', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      _host(const McpResourceCard(uri: 'ui://user:secret@checkout/cart')),
    );

    expect(find.textContaining('secret'), findsNothing);
    expect(find.textContaining('user'), findsNothing);
    expect(find.text('ui://checkout/cart'), findsOneWidget);
    await tester.tap(find.byType(ToolValueCopyButton));
    await tester.pump();
    expect(copied, 'ui://checkout/cart');
  });

  testWidgets('a resource card shows nothing of an unreadable address', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const McpResourceCard(uri: 'ui://user:p@ss@host/cart')),
    );

    expect(find.textContaining('p@'), findsNothing);
    expect(find.textContaining('user'), findsNothing);
    expect(find.byType(ToolValueCopyButton), findsNothing);
    expect(find.text('This resource can\'t be loaded here.'), findsOneWidget);
  });

  testWidgets('the omission note is a plural', (tester) async {
    await tester.pumpWidget(
      _host(
        McpContentView(result: _result([const McpTextItem('a')], omitted: 1)),
      ),
    );
    expect(find.text('1 item not shown'), findsOneWidget);

    await tester.pumpWidget(
      _host(
        McpContentView(result: _result([const McpTextItem('a')], omitted: 3)),
      ),
    );
    expect(find.text('3 items not shown'), findsOneWidget);
  });

  testWidgets('an error result says the server reported an error', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([const McpTextItem('No such cart')], isError: true),
        ),
      ),
    );

    expect(find.text('The MCP server reported an error.'), findsOneWidget);
    expect(find.text('No such cart'), findsOneWidget);
  });

  testWidgets('a resource with no body draws one generic line, not a note', (
    tester,
  ) async {
    final result = parseMcpContent(
      mcpCallResult([mcpResource(mimeType: 'application/json')]),
    );

    await tester.pumpWidget(_host(McpContentView(result: result!)));

    expect(find.text('Unsupported content: application/json'), findsOneWidget);
    expect(find.textContaining('not shown'), findsNothing);
  });

  testWidgets('an unknown item is one line and the rest still draws', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([
            const McpUnsupportedItem(label: 'audio'),
            const McpTextItem('after'),
          ]),
        ),
      ),
    );

    expect(find.text('Unsupported content: audio'), findsOneWidget);
    expect(find.text('after'), findsOneWidget);
  });

  testWidgets('the app card opens the viewer on source, with no preview', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const McpContentView(
          result: McpContentResult(
            items: [
              McpAppItem(
                html: '<h1>Checkout app</h1>',
                title: 'Checkout',
                uri: 'ui://checkout',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(McpAppCard), findsOneWidget);
    expect(find.text('Checkout'), findsOneWidget);
    expect(find.text('MCP app'), findsOneWidget);

    await tester.tap(find.byType(McpAppCard));
    await tester.pumpAndSettle();

    final viewer = tester.widget<ArtifactViewer>(find.byType(ArtifactViewer));
    expect(viewer.initiallyPreviewing, isFalse);
    expect(find.byType(ArtifactPreview), findsNothing);
    expect(
      tester.widget<HermesCodeBlock>(find.byType(HermesCodeBlock)).codes,
      '<h1>Checkout app</h1>',
    );
  });

  testWidgets('an untitled app reads as an untitled app', (tester) async {
    await tester.pumpWidget(
      _host(
        const McpContentView(
          result: McpContentResult(items: [McpAppItem(html: '<p>x</p>')]),
        ),
      ),
    );
    expect(find.text('Untitled app'), findsOneWidget);
  });

  testWidgets('every item at 320 pt and 2x text does not overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([
            const McpTextItem('A long line of text that has to wrap.'),
            const McpImageItem(
              data: mcpOnePixelPngBase64,
              mimeType: 'image/png',
            ),
            const McpAppItem(html: '<p>x</p>'),
            const McpJsonItem('{\n  "a": 1\n}'),
            const McpResourceItem(uri: 'ui://checkout/cart'),
            const McpUnsupportedItem(label: 'audio'),
          ], omitted: 2),
        ),
        width: 320,
        textScale: 2,
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('German chrome comes from the ARB files', (tester) async {
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([const McpResourceItem(uri: 'ui://checkout/cart')]),
        ),
        locale: const Locale('de'),
      ),
    );

    expect(
      find.text(
        'Diese Ressource kann hier nicht geladen werden. '
        'Ihre Adresse lässt sich kopieren.',
      ),
      findsOneWidget,
    );
    expect(find.byType(ToolValueCopyButton), findsOneWidget);
  });

  testWidgets('records one breadcrumb with counts only', (tester) async {
    final trail = BreadcrumbTrail();
    await tester.pumpWidget(
      _host(
        McpContentView(
          result: _result([
            const McpTextItem('secret text'),
            const McpResourceItem(uri: 'ui://secret/place'),
          ], omitted: 1),
        ),
        breadcrumbs: Breadcrumbs.of(trail),
      ),
    );
    await tester.pump();

    expect(trail.recent, hasLength(1));
    expect(trail.recent.single.name, 'chat.mcp.rendered');
    expect(trail.recent.single.attributes, {
      'items': 2,
      'omitted': 1,
      'error': false,
    });
    expect(
      jsonEncode(trail.recent.single.attributes),
      isNot(contains('secret')),
    );
  });
}
