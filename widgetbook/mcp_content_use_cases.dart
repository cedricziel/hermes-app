import 'dart:convert';

import 'package:hermes_app/src/chat/parts/mcp/mcp_content.dart';
import 'package:hermes_app/src/chat/parts/mcp/widgets/mcp_app_card.dart';
import 'package:hermes_app/src/chat/parts/mcp/widgets/mcp_content_view.dart';
import 'package:hermes_app/src/chat/parts/mcp/widgets/mcp_resource_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

import '../test/support/mcp_fixtures.dart';
import 'frame.dart';

const _app = McpAppItem(
  html:
      '<!doctype html><html><body><h1>Checkout</h1>'
      '<p>One item in the cart.</p></body></html>',
  title: 'Checkout',
  uri: 'ui://checkout/app',
);

const _resource = McpResourceItem(
  uri: 'ui://checkout/cart',
  mimeType: 'text/html',
);

final _image = McpImageItem(
  bytes: base64Decode(mcpCatalogPngBase64),
  mimeType: 'image/png',
);

/// One result at 320 pt with 2x text, as a small phone shows it.
class _Narrow extends StatelessWidget {
  const _Narrow(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: const TextScaler.linear(2)),
    child: frame(child, maxWidth: 320),
  );
}

WidgetbookNode mcpContentNode() => WidgetbookFolder(
  name: 'MCP content',
  children: [
    WidgetbookComponent(
      name: 'Result',
      useCases: [
        WidgetbookUseCase(
          name: 'Text',
          builder: (_) => frame(
            McpContentView(
              result: McpContentResult(
                items: [
                  const McpTextItem(
                    'The cart holds one item. It ships on Tuesday.',
                  ),
                ],
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Image',
          builder: (_) =>
              frame(McpContentView(result: McpContentResult(items: [_image]))),
        ),
        WidgetbookUseCase(
          name: 'App and JSON',
          builder: (_) => frame(
            McpContentView(
              result: McpContentResult(
                items: [
                  _app,
                  const McpJsonItem('{\n  "items": 1,\n  "currency": "EUR"\n}'),
                ],
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Resource that cannot be loaded',
          builder: (_) => frame(
            McpContentView(result: const McpContentResult(items: [_resource])),
          ),
        ),
        WidgetbookUseCase(
          name: 'Unsupported item',
          builder: (_) => frame(
            McpContentView(
              result: const McpContentResult(
                items: [
                  McpUnsupportedItem(label: 'audio'),
                  McpTextItem('The rest of the result still draws.'),
                ],
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Over the limits',
          builder: (_) => frame(
            McpContentView(
              result: McpContentResult(
                items: [const McpTextItem('The first items fit.')],
                omitted: 3,
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Error result',
          builder: (_) => frame(
            McpContentView(
              result: const McpContentResult(
                items: [McpTextItem('No such cart.')],
                isError: true,
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Text, small phone at 2x text',
          builder: (_) => _Narrow(
            McpContentView(
              result: McpContentResult(
                items: [McpTextItem('The cart holds one item. ' * 8)],
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'App card',
      useCases: [
        WidgetbookUseCase(
          name: 'Titled',
          builder: (_) => frame(McpAppCard(item: _app)),
        ),
        WidgetbookUseCase(
          name: 'Untitled',
          builder: (_) => frame(
            const McpAppCard(
              item: McpAppItem(html: '<p>Hello</p>', uri: 'ui://hello'),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Titled, small phone at 2x text',
          builder: (_) => _Narrow(McpAppCard(item: _app)),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Resource card',
      useCases: [
        WidgetbookUseCase(
          name: 'A ui address',
          builder: (_) => frame(
            const McpResourceCard(
              uri: 'ui://checkout/cart',
              mimeType: 'text/html',
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Without a MIME type',
          builder: (_) =>
              frame(const McpResourceCard(uri: 'ui://checkout/cart')),
        ),
        WidgetbookUseCase(
          name: 'A ui address, small phone at 2x text',
          builder: (_) => _Narrow(
            const McpResourceCard(
              uri: 'ui://checkout/a/long/address/that/has/to/wrap',
              mimeType: 'text/html',
            ),
          ),
        ),
      ],
    ),
  ],
);
