import 'package:hermes_app/src/chat/renderers/chat_chart.dart';
import 'package:hermes_app/src/chat/renderers/chat_file_tree.dart';
import 'package:hermes_app/src/chat/renderers/chat_mermaid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

import 'frame.dart';

Widget _scaled(double scale, Widget child) => Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child,
  ),
);

Widget _german(Widget child) => Builder(
  builder: (context) => Localizations.override(
    context: context,
    locale: const Locale('de'),
    child: child,
  ),
);

final _revenue = ChatChartSeries(
  label: 'Revenue',
  values: const [12, 18, 9, 24, 20, 31, 28],
);

final _costs = ChatChartSeries(
  label: 'Costs',
  values: const [8, 11, 10, 14, 13, 17, 16],
);

final _many = ChatChartSeries(
  label: 'Requests',
  values: [for (var i = 0; i < 200; i++) (i % 23) * 2.0 - 12],
);

final _flat = ChatChartSeries(
  label: 'Uptime',
  values: const [99.9, 99.9, 99.9, 99.9, 99.9, 99.9],
);

List<ChatFileChange> _changes(int count) => [
  for (var i = 0; i < count; i++)
    ChatFileChange(
      path: 'lib/src/a_rather_long_folder_name/file_with_a_long_name_$i.dart',
      added: i % 9,
      removed: i % 4,
    ),
];

const _fileChanges = [
  ChatFileChange(path: 'lib/src/chat/renderers/chat_chart.dart', added: 180),
  ChatFileChange(
    path: 'lib/src/chat/renderers/chat_file_tree.dart',
    added: 240,
    removed: 12,
  ),
  ChatFileChange(
    path: 'lib/src/chat/renderers/chat_mermaid.dart',
    added: 320,
    removed: 30,
  ),
  ChatFileChange(path: 'test/chat/renderers/chat_chart_test.dart', added: 90),
  ChatFileChange(path: 'README.md', added: 4, removed: 1),
];

const _unsafeChanges = [
  ChatFileChange(path: '../../etc/passwd', added: 1, removed: 2),
  ChatFileChange(path: '/etc/hosts', added: 3),
  ChatFileChange(path: r'C:\Windows\system.ini', added: 1),
  ChatFileChange(path: 'lib/ok.dart', added: 2),
];

const _flow = '''
flowchart TD
  A[Start] -->|yes| B{Ready?}
  B -->|yes| C[Ship it]
  B -->|no| D[Fix it]
  D --> B
''';

const _wideFlow = '''
graph LR
  A[Request] --> B[Parse]
  B --> C[Render]
  C --> D[Scroll]
  D --> E[Read]
  E --> F[Done]
''';

const _cycle = '''
flowchart TD
  A[Start] --> B[Work]
  B --> C[Check]
  C --> A
''';

const _unsupported = '''
sequenceDiagram
  Alice->>Bob: Hello
  Bob-->>Alice: Hi
''';

WidgetbookNode chatRendererNode() => WidgetbookFolder(
  name: 'Chat renderers',
  children: [
    WidgetbookComponent(
      name: 'ChatChart',
      useCases: [
        WidgetbookUseCase(
          name: 'Bar, one series',
          builder: (_) => frame(
            ChatChart(kind: ChatChartKind.bar, series: [_revenue]),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'Line, two series and labels',
          builder: (_) => frame(
            ChatChart(
              kind: ChatChartKind.line,
              series: [_revenue, _costs],
              xLabels: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
              valueAxisLabel: 'USD',
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'Area, negative values',
          builder: (_) => frame(
            ChatChart(
              kind: ChatChartKind.area,
              series: [
                ChatChartSeries(
                  label: 'Balance',
                  values: const [-8, -3, 4, 9, 2, -5],
                ),
              ],
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'No data',
          builder: (_) => frame(
            const ChatChart(kind: ChatChartKind.bar, series: []),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'One point',
          builder: (_) => frame(
            const ChatChart(
              kind: ChatChartKind.line,
              series: [
                ChatChartSeries(label: 'Only', values: [4]),
              ],
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'Two hundred points',
          builder: (_) => frame(
            ChatChart(
              kind: ChatChartKind.line,
              series: [_many],
              xLabels: [for (var i = 0; i < 200; i++) 'p$i'],
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'Partial series',
          builder: (_) => frame(
            ChatChart(
              kind: ChatChartKind.line,
              series: const [
                ChatChartSeries(label: 'Revenue', values: [12, 18, 9, 24]),
                ChatChartSeries(label: 'Costs', values: [8, 11]),
              ],
              xLabels: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'All values equal',
          builder: (_) => frame(
            ChatChart(kind: ChatChartKind.bar, series: [_flat]),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'No legend',
          builder: (_) => frame(
            ChatChart(
              kind: ChatChartKind.line,
              series: [_revenue, _costs],
              showLegend: false,
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: '320 pt and 2x text',
          builder: (_) => _scaled(
            2,
            frame(
              ChatChart(
                kind: ChatChartKind.bar,
                series: [_revenue, _costs],
                xLabels: const [
                  'Mon',
                  'Tue',
                  'Wed',
                  'Thu',
                  'Fri',
                  'Sat',
                  'Sun',
                ],
                valueAxisLabel: 'USD',
              ),
              maxWidth: 320,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: '320 pt and 3x text',
          builder: (_) => _scaled(
            3,
            frame(
              ChatChart(
                kind: ChatChartKind.line,
                series: [_revenue, _costs],
                xLabels: const [
                  'Mon',
                  'Tue',
                  'Wed',
                  'Thu',
                  'Fri',
                  'Sat',
                  'Sun',
                ],
                valueAxisLabel: 'USD',
              ),
              maxWidth: 320,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: '900 pt and 2x text',
          builder: (_) => _scaled(
            2,
            frame(
              ChatChart(
                kind: ChatChartKind.line,
                series: [_revenue, _costs],
                xLabels: const [
                  'Mon',
                  'Tue',
                  'Wed',
                  'Thu',
                  'Fri',
                  'Sat',
                  'Sun',
                ],
                valueAxisLabel: 'USD',
              ),
              maxWidth: 900,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'German',
          builder: (_) => _german(
            frame(
              ChatChart(
                kind: ChatChartKind.line,
                series: [_revenue, _costs],
                xLabels: const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'],
              ),
              maxWidth: 480,
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ChatFileTree',
      useCases: [
        WidgetbookUseCase(
          name: 'Folders and churn',
          builder: (_) =>
              frame(const ChatFileTree(changes: _fileChanges), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: 'Long names',
          builder: (_) => frame(
            const ChatFileTree(
              changes: [
                ChatFileChange(
                  path: 'lib/src/a_very/deeply/nested/folder/with_a_file_name_that_never_ends_and_keeps.dart',
                  added: 12,
                  removed: 3,
                ),
                ChatFileChange(
                  path: 'lib/src/another/deeply/nested/folder/another_long_name.dart',
                  added: 2,
                ),
              ],
            ),
            maxWidth: 320,
          ),
        ),
        WidgetbookUseCase(
          name: 'Depth cap and churn',
          builder: (_) => _scaled(
            3,
            frame(
              const ChatFileTree(
                changes: [
                  ChatFileChange(
                    path: 'd0/d1/d2/d3/d4/d5/d6/d7/d8/d9/d10/file.dart',
                    added: 123456,
                    removed: 98765,
                  ),
                ],
              ),
              maxWidth: 320,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Unsafe paths',
          builder: (_) =>
              frame(const ChatFileTree(changes: _unsafeChanges), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: 'Three hundred paths',
          builder: (_) =>
              frame(ChatFileTree(changes: _changes(320)), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: 'No churn',
          builder: (_) => frame(
            const ChatFileTree(
              changes: [
                ChatFileChange(path: 'lib/renamed.dart'),
                ChatFileChange(path: 'lib/other.dart'),
              ],
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'Empty',
          builder: (_) => frame(const ChatFileTree(changes: []), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: '320 pt and 2x text',
          builder: (_) => _scaled(
            2,
            frame(const ChatFileTree(changes: _fileChanges), maxWidth: 320),
          ),
        ),
        WidgetbookUseCase(
          name: '900 pt and 2x text',
          builder: (_) => _scaled(
            2,
            frame(const ChatFileTree(changes: _fileChanges), maxWidth: 900),
          ),
        ),
        WidgetbookUseCase(
          name: 'German',
          builder: (_) => _german(
            frame(const ChatFileTree(changes: _fileChanges), maxWidth: 480),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ChatMermaid',
      useCases: [
        WidgetbookUseCase(
          name: 'Top-down flow',
          builder: (_) =>
              frame(const ChatMermaid(source: _flow), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: 'Left to right',
          builder: (_) =>
              frame(const ChatMermaid(source: _wideFlow), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: 'Left to right, a long edge label',
          builder: (_) => frame(
            const ChatMermaid(
              source: '''
graph LR
  A[Start] -->|a label much longer than yes| B[Parse]
  B --> C[Done]
''',
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'Top-down, a long edge label',
          builder: (_) => frame(
            const ChatMermaid(
              source: '''
flowchart TD
  A[Start] -->|deploys to production after the review passes| B[Ready]
''',
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'Shapes and a chain',
          builder: (_) => frame(
            const ChatMermaid(
              source: '''
flowchart TD
  A(Start) --> B[Fetch] --> C{Ok?}
  C -->|yes| D[Write]
''',
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'A cycle',
          builder: (_) =>
              frame(const ChatMermaid(source: _cycle), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: 'Self-loop',
          builder: (_) => frame(
            const ChatMermaid(source: 'flowchart TD\nA[Start] --> A'),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'German',
          builder: (_) =>
              _german(frame(const ChatMermaid(source: _flow), maxWidth: 480)),
        ),
        WidgetbookUseCase(
          name: 'Subgraph ignored',
          builder: (_) => frame(
            const ChatMermaid(
              source: '''
flowchart LR
  subgraph one
  A --> B
  end
  style A fill:#fff
''',
            ),
            maxWidth: 480,
          ),
        ),
        WidgetbookUseCase(
          name: 'Source fallback',
          builder: (_) =>
              frame(const ChatMermaid(source: _unsupported), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: 'Empty',
          builder: (_) =>
              frame(const ChatMermaid(source: 'flowchart TD'), maxWidth: 480),
        ),
        WidgetbookUseCase(
          name: 'Wide at 320 pt and 2x text',
          builder: (_) => _scaled(
            2,
            frame(const ChatMermaid(source: _wideFlow), maxWidth: 320),
          ),
        ),
        WidgetbookUseCase(
          name: '900 pt and 2x text',
          builder: (_) => _scaled(
            2,
            frame(const ChatMermaid(source: _wideFlow), maxWidth: 900),
          ),
        ),
      ],
    ),
  ],
);
