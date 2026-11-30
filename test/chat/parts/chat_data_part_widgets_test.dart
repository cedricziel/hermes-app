import 'dart:async';
import 'dart:convert';

import 'package:flutter_otel/flutter_otel.dart' show BreadcrumbTrail;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/generated/app_localizations.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/parts/chat_data_part.dart';
import 'package:hermes_app/src/chat/parts/chat_part_receipts.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_card_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_empty_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_facts_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_link_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_options_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_progress_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_slot.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_table_view.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_group.dart';
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../support/test_localizations.dart';

Widget _host(
  Widget child, {
  Locale locale = const Locale('en'),
  Breadcrumbs? breadcrumbs,
  double width = 360,
}) {
  final app = MaterialApp(
    theme: buildHermesLightTheme(),
    builder: (_, child) => AppThemeScopes(child: child!),
    locale: locale,
    localizationsDelegates: kTestLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SizedBox(width: width, child: child),
      ),
    ),
  );
  return breadcrumbs == null
      ? app
      : Provider<Breadcrumbs>.value(value: breadcrumbs, child: app);
}

void main() {
  group('card', () {
    testWidgets('shows its title, body, facts and link title', (tester) async {
      await tester.pumpWidget(
        _host(
          ChatDataPartCardView(
            part: const ChatCardPart(
              title: 'Build',
              body: 'Green',
              facts: [ChatDataFact(label: 'Branch', value: 'main')],
              link: ChatDataLink(
                url: 'https://example.com/build',
                title: 'Builds',
              ),
            ),
            onOpenLink: (_) {},
          ),
        ),
      );

      expect(find.text('Build'), findsOneWidget);
      expect(find.text('Green'), findsOneWidget);
      expect(find.text('Branch'), findsOneWidget);
      expect(find.text('main'), findsOneWidget);
      expect(find.text('Builds'), findsOneWidget);
    });

    testWidgets('does not throw on very long text at 320 pt', (tester) async {
      await tester.pumpWidget(
        _host(
          ChatDataPartCardView(
            part: ChatCardPart(
              title: 'Build ${'x' * 500}',
              body: 'Body ${'y' * 500}',
            ),
          ),
          width: 320,
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('facts shows every row in order', (tester) async {
    await tester.pumpWidget(
      _host(
        const ChatDataPartFactsView(
          part: ChatFactsPart(
            rows: [
              ChatDataFact(label: 'Branch', value: 'main'),
              ChatDataFact(label: 'Commit', value: '4f2a'),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Branch'), findsOneWidget);
    expect(find.text('main'), findsOneWidget);
    expect(find.text('Commit'), findsOneWidget);
    expect(find.text('4f2a'), findsOneWidget);
  });

  testWidgets('facts paint a lone surrogate', (tester) async {
    await tester.pumpWidget(
      _host(
        const ChatDataPartFactsView(
          part: ChatFactsPart(
            rows: [ChatDataFact(label: 'L\ud800', value: 'V\udc00')],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('L\uFFFD'), findsOneWidget);
    expect(find.text('V\uFFFD'), findsOneWidget);
  });

  testWidgets('table shows its header and rows and scrolls sideways', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const ChatDataPartTableView(
          part: ChatTablePart(
            columns: ['Name', 'Status'],
            rows: [
              ['build', 'green'],
            ],
          ),
        ),
        width: 320,
      ),
    );

    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Status'), findsOneWidget);
    expect(find.text('build'), findsOneWidget);
    expect(find.text('green'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      ),
      findsOneWidget,
    );
  });

  testWidgets('table keeps a ragged row from throwing', (tester) async {
    await tester.pumpWidget(
      _host(
        const ChatDataPartTableView(
          part: ChatTablePart(
            columns: ['Name', 'Status'],
            rows: [
              ['only one'],
            ],
          ),
        ),
        width: 320,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('only one'), findsOneWidget);
  });

  testWidgets('a table paints one page and adds the rest', (tester) async {
    final rows = [
      for (var i = 0; i < ChatDataPartTableView.pageSize * 2; i++) ['row $i'],
    ];
    await tester.pumpWidget(
      _host(
        ChatDataPartTableView(
          part: ChatTablePart(columns: const ['Name'], rows: rows),
        ),
        width: 320,
      ),
    );

    expect(find.text('row 49'), findsOneWidget);
    expect(find.text('row 50'), findsNothing);
    expect(find.text('Showing 50 of 100 rows'), findsOneWidget);

    await tester.ensureVisible(find.text('Show 50 more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 50 more'));
    await tester.pump();

    expect(find.text('row 99'), findsOneWidget);
  });

  testWidgets('a table cuts a very long cell for display', (tester) async {
    final long = 'x' * 500;
    await tester.pumpWidget(
      _host(
        ChatDataPartTableView(
          part: ChatTablePart(
            columns: const ['Value'],
            rows: [
              [long],
            ],
          ),
        ),
        width: 320,
      ),
    );

    final cell = tester.widget<Text>(find.textContaining('xxxx'));
    expect(cell.data, endsWith('…'));
    expect(
      cell.data!.runes.length,
      lessThanOrEqualTo(ChatDataPartTableView.maxCellChars + 1),
    );
    expect(find.text(long), findsNothing);
  });

  testWidgets('a table uses bounded fixed columns', (tester) async {
    await tester.pumpWidget(
      _host(
        const ChatDataPartTableView(
          part: ChatTablePart(
            columns: ['Name', 'Status'],
            rows: [
              ['build', 'green'],
            ],
          ),
        ),
        width: 320,
      ),
    );

    final table = tester.widget<Table>(find.byType(Table));
    expect(table.defaultColumnWidth, isNot(isA<IntrinsicColumnWidth>()));
    final widths = table.columnWidths?.values
        .whereType<FixedColumnWidth>()
        .toList();
    expect(widths, hasLength(2));
    expect(
      widths!.every((width) => width.value >= 96 && width.value <= 280),
      isTrue,
    );
  });

  group('options', () {
    testWidgets('a tap sends the label once and leaves a receipt', (
      tester,
    ) async {
      final sent = <String>[];
      await tester.pumpWidget(
        _host(
          ChatDataPartOptionsView(
            part: const ChatOptionsPart(
              prompt: 'Retry the build?',
              options: [
                ChatDataOption(id: 'retry', label: 'Retry'),
                ChatDataOption(id: 'skip', label: 'Skip'),
              ],
            ),
            onSend: (label) async {
              sent.add(label);
              return true;
            },
          ),
        ),
      );

      expect(find.text('Retry the build?'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();

      expect(sent, ['Retry']);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Sent'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.text('Skip'), findsNothing);

      await tester.pump();
      expect(sent, ['Retry']);
    });

    testWidgets('a refused send leaves the choices and writes no receipt', (
      tester,
    ) async {
      final sent = <String>[];
      await tester.pumpWidget(
        _host(
          ChatDataPartOptionsView(
            part: const ChatOptionsPart(
              prompt: 'Retry the build?',
              options: [ChatDataOption(id: 'retry', label: 'Retry')],
            ),
            onSend: (label) async {
              sent.add(label);
              return false;
            },
          ),
        ),
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();

      expect(sent, ['Retry']);
      expect(find.text('Sent'), findsNothing);
      expect(find.byType(OutlinedButton), findsOneWidget);
    });

    testWidgets('a send in flight disables the choices', (tester) async {
      final answer = Completer<bool>();
      final sent = <String>[];
      await tester.pumpWidget(
        _host(
          ChatDataPartOptionsView(
            part: const ChatOptionsPart(
              prompt: 'Retry the build?',
              options: [
                ChatDataOption(id: 'retry', label: 'Retry'),
                ChatDataOption(id: 'skip', label: 'Skip'),
              ],
            ),
            onSend: (label) {
              sent.add(label);
              return answer.future;
            },
          ),
        ),
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();

      final buttons = tester
          .widgetList<OutlinedButton>(find.byType(OutlinedButton))
          .toList();
      expect(buttons, hasLength(2));
      expect(buttons.map((button) => button.onPressed).toList(), [null, null]);

      answer.complete(true);
      await tester.pump();
      expect(find.text('Sent'), findsOneWidget);
      expect(sent, ['Retry']);
    });

    testWidgets('without a send callback the choices are disabled and say so', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const ChatDataPartOptionsView(
            part: ChatOptionsPart(
              prompt: 'Retry the build?',
              options: [ChatDataOption(id: 'retry', label: 'Retry')],
            ),
          ),
        ),
      );

      final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      expect(button.onPressed, isNull);
      expect(find.text('A choice can\'t be sent from here.'), findsOneWidget);
    });

    testWidgets('a slash-labelled choice is visibly unsendable', (
      tester,
    ) async {
      final sent = <String>[];
      await tester.pumpWidget(
        _host(
          ChatDataPartOptionsView(
            part: const ChatOptionsPart(
              prompt: 'What next?',
              options: [
                ChatDataOption(id: 'undo', label: '/undo'),
                ChatDataOption(id: 'retry', label: 'Retry'),
              ],
            ),
            onSend: (label) async {
              sent.add(label);
              return true;
            },
          ),
        ),
      );

      final undo = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '/undo'),
      );
      expect(undo.onPressed, isNull);
      expect(
        find.text('This choice can\'t be sent as a message.'),
        findsOneWidget,
      );
      final retry = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Retry'),
      );
      expect(retry.onPressed, isNotNull);

      await tester.tap(find.widgetWithText(OutlinedButton, '/undo'));
      await tester.pump();
      expect(sent, isEmpty);
    });

    testWidgets('a part that already sent a choice is read-only', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const ChatDataPartOptionsView(
            part: ChatOptionsPart(
              prompt: 'Retry the build?',
              options: [ChatDataOption(id: 'retry', label: 'Retry')],
            ),
            initialChoice: 'Retry',
          ),
        ),
      );

      expect(find.text('Sent'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);
    });

    testWidgets('says why in German', (tester) async {
      await tester.pumpWidget(
        _host(
          const ChatDataPartOptionsView(
            part: ChatOptionsPart(
              prompt: 'Erneut versuchen?',
              options: [ChatDataOption(id: 'retry', label: 'Erneut')],
            ),
          ),
          locale: const Locale('de'),
        ),
      );

      expect(
        find.text('Eine Auswahl kann von hier nicht gesendet werden.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('progress shows the percentage and its steps', (tester) async {
    await tester.pumpWidget(
      _host(
        const ChatDataPartProgressView(
          part: ChatProgressPart(
            label: 'Deploying',
            percent: 40,
            steps: [
              ChatDataStep(label: 'Fetch', state: ChatDataStepState.done),
              ChatDataStep(label: 'Build', state: ChatDataStepState.active),
              ChatDataStep(label: 'Ship', state: ChatDataStepState.pending),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Deploying'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('Fetch'), findsOneWidget);
    expect(find.text('Build'), findsOneWidget);
    expect(find.text('Ship'), findsOneWidget);
  });

  group('link', () {
    testWidgets('a safe address opens through the callback', (tester) async {
      final opened = <Uri>[];
      await tester.pumpWidget(
        _host(
          ChatDataPartLinkView(
            part: const ChatLinkPart(
              link: ChatDataLink(
                url: 'https://example.com/build',
                title: 'Builds',
              ),
            ),
            onOpenLink: opened.add,
          ),
        ),
      );

      await tester.tap(find.text('Builds'));
      await tester.pump();

      expect(opened, [Uri.parse('https://example.com/build')]);
    });

    testWidgets('an address with credentials never opens and hides them', (
      tester,
    ) async {
      final opened = <Uri>[];
      await tester.pumpWidget(
        _host(
          ChatDataPartLinkView(
            part: const ChatLinkPart(
              link: ChatDataLink(
                url: 'https://user:secret@example.com/path',
                title: 'Builds',
              ),
            ),
            onOpenLink: opened.add,
          ),
        ),
      );

      expect(find.textContaining('secret'), findsNothing);
      expect(find.textContaining('user:'), findsNothing);
      await tester.tap(find.text('Builds'));
      await tester.pump();
      expect(opened, isEmpty);
      expect(find.textContaining('user name or password'), findsOneWidget);
    });

    testWidgets('another scheme never opens', (tester) async {
      final opened = <Uri>[];
      await tester.pumpWidget(
        _host(
          ChatDataPartLinkView(
            part: const ChatLinkPart(
              link: ChatDataLink(url: 'javascript:alert(1)'),
            ),
            onOpenLink: opened.add,
          ),
        ),
      );

      await tester.tap(find.text('javascript:alert(1)'));
      await tester.pump();
      expect(opened, isEmpty);
    });
  });

  testWidgets('the empty state says there is nothing to show', (tester) async {
    await tester.pumpWidget(_host(const ChatDataPartEmptyView()));

    expect(find.text('Nothing to show'), findsOneWidget);
  });

  group('slot', () {
    ToolCall call(
      Object? result, {
      ToolCallStatus status = ToolCallStatus.completed,
    }) => ToolCall(
      name: 'plugin_render',
      summary: '',
      resultData: result,
      status: status,
    );

    testWidgets('draws a valid part and records one breadcrumb', (
      tester,
    ) async {
      final trail = BreadcrumbTrail();
      await tester.pumpWidget(
        _host(
          ChatDataPartSlot(
            call: call({
              'ui': {'type': 'card', 'title': 'Build'},
            }),
          ),
          breadcrumbs: Breadcrumbs.of(trail),
        ),
      );

      expect(find.text('Build'), findsOneWidget);
      expect(trail.recent, hasLength(1));
      expect(trail.recent.single.name, 'chat.part.rendered');
      expect(trail.recent.single.attributes, {
        'type': 'card',
        'outcome': 'rendered',
      });
    });

    testWidgets('a malformed payload draws nothing and records invalid', (
      tester,
    ) async {
      final trail = BreadcrumbTrail();
      await tester.pumpWidget(
        _host(
          ChatDataPartSlot(
            call: call({
              'ui': {'type': 'table', 'columns': 'nope'},
            }),
          ),
          breadcrumbs: Breadcrumbs.of(trail),
        ),
      );

      expect(find.byType(ChatDataPartTableView), findsNothing);
      expect(trail.recent.single.attributes, {
        'type': 'table',
        'outcome': 'invalid',
      });
    });

    testWidgets('an empty part draws the fallback and records fallback', (
      tester,
    ) async {
      final trail = BreadcrumbTrail();
      await tester.pumpWidget(
        _host(
          ChatDataPartSlot(
            call: call({
              'ui': {'type': 'card'},
            }),
          ),
          breadcrumbs: Breadcrumbs.of(trail),
        ),
      );

      expect(find.byType(ChatDataPartEmptyView), findsOneWidget);
      expect(trail.recent.single.attributes, {
        'type': 'card',
        'outcome': 'fallback',
      });
    });

    testWidgets('a call without a ui object records nothing', (tester) async {
      final trail = BreadcrumbTrail();
      await tester.pumpWidget(
        _host(
          ChatDataPartSlot(call: call({'ok': true})),
          breadcrumbs: Breadcrumbs.of(trail),
        ),
      );

      expect(trail.recent, isEmpty);
    });

    testWidgets('an accepted choice survives the send path dropping', (
      tester,
    ) async {
      final receipts = ChatPartReceipts();
      final answer = Completer<bool>();
      const key = 'chat\u0000msg\u0000id:2';
      final part = call({
        'ui': {
          'type': 'options',
          'prompt': 'Retry?',
          'options': [
            {'id': 'retry', 'label': 'Retry'},
          ],
        },
      });
      Widget slot({ChatPartSend? onChoose}) => _host(
        ChatDataPartSlot(
          call: part,
          receipts: receipts,
          receiptKey: key,
          onChoose: onChoose,
        ),
      );

      await tester.pumpWidget(slot(onChoose: (label) => answer.future));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      // The screen drops the send path while the prompt is on its way back.
      await tester.pumpWidget(slot());
      answer.complete(true);
      await tester.pump();

      expect(receipts.choiceFor(key), 'Retry');
      await tester.pumpWidget(slot());
      expect(find.text('Sent'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);
    });

    testWidgets('an accepted choice outlives its row being removed', (
      tester,
    ) async {
      final receipts = ChatPartReceipts();
      final answer = Completer<bool>();
      final sent = <String>[];
      const key = 'chat\u0000msg\u0000id:3';
      final part = call({
        'ui': {
          'type': 'options',
          'prompt': 'Retry?',
          'options': [
            {'id': 'retry', 'label': 'Retry'},
          ],
        },
      });
      Widget slot(ChatPartSend onChoose) => _host(
        ChatDataPartSlot(
          call: part,
          receipts: receipts,
          receiptKey: key,
          onChoose: onChoose,
        ),
      );

      await tester.pumpWidget(
        slot((label) {
          sent.add(label);
          return answer.future;
        }),
      );
      await tester.tap(find.text('Retry'));
      await tester.pump();
      // The whole row goes while the prompt is still on its way back.
      await tester.pumpWidget(const SizedBox.shrink());
      answer.complete(true);
      await tester.pump();

      expect(receipts.choiceFor(key), 'Retry');
      await tester.pumpWidget(
        slot((label) {
          sent.add(label);
          return Future.value(true);
        }),
      );
      expect(find.text('Sent'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Retry'), findsNothing);
    });

    testWidgets('a re-resolved options part cannot send a second choice', (
      tester,
    ) async {
      final receipts = ChatPartReceipts();
      final answer = Completer<bool>();
      final sent = <String>[];
      const key = 'chat\u0000msg\u0000id:4';
      final part = call({
        'ui': {
          'type': 'options',
          'prompt': 'Retry?',
          'options': [
            {'id': 'retry', 'label': 'Retry'},
          ],
        },
      });
      Widget slot(ChatPartSend onChoose) => _host(
        ChatDataPartSlot(
          call: part,
          receipts: receipts,
          receiptKey: key,
          onChoose: onChoose,
        ),
      );

      await tester.pumpWidget(
        slot((label) {
          sent.add(label);
          return answer.future;
        }),
      );
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(sent, ['Retry']);

      // The screen hands the slot another send path while the first is still
      // pending; the live control must not come back.
      await tester.pumpWidget(
        slot((label) {
          sent.add(label);
          return Future.value(true);
        }),
      );
      final again = find.widgetWithText(OutlinedButton, 'Retry');
      if (again.evaluate().isNotEmpty) {
        await tester.tap(again);
        await tester.pump();
      }
      expect(sent, ['Retry']);

      answer.complete(true);
      await tester.pump();
      expect(receipts.choiceFor(key), 'Retry');
      await tester.pumpWidget(
        slot((label) {
          sent.add(label);
          return Future.value(true);
        }),
      );
      expect(find.text('Sent'), findsOneWidget);
    });

    testWidgets('a receipt survives the row being rebuilt', (tester) async {
      final receipts = ChatPartReceipts();
      final sent = <String>[];
      const key = 'chat\u0000msg\u0000id:1';
      final part = call({
        'ui': {
          'type': 'options',
          'prompt': 'Retry?',
          'options': [
            {'id': 'retry', 'label': 'Retry'},
          ],
        },
      });

      await tester.pumpWidget(
        _host(
          ChatDataPartSlot(
            call: part,
            receipts: receipts,
            receiptKey: key,
            onChoose: (label) async {
              sent.add(label);
              return true;
            },
          ),
        ),
      );
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(receipts.choiceFor(key), 'Retry');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _host(
          ChatDataPartSlot(
            call: part,
            receipts: receipts,
            receiptKey: key,
            onChoose: (label) async {
              sent.add(label);
              return true;
            },
          ),
        ),
      );

      expect(find.text('Sent'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);
    });

    testWidgets('a slot rebuilt without a send path no longer sends', (
      tester,
    ) async {
      var sent = 0;
      final part = call({
        'ui': {
          'type': 'options',
          'prompt': 'Retry?',
          'options': [
            {'id': 'retry', 'label': 'Retry'},
          ],
        },
      });
      await tester.pumpWidget(
        _host(
          ChatDataPartSlot(
            call: part,
            onChoose: (label) async {
              sent++;
              return true;
            },
          ),
        ),
      );
      await tester.pumpWidget(_host(ChatDataPartSlot(call: part)));

      expect(find.text('A choice can\'t be sent from here.'), findsOneWidget);
      await tester.tap(find.text('Retry'), warnIfMissed: false);
      await tester.pump();
      expect(sent, 0);
    });

    testWidgets('a failed call with a ui object records nothing', (
      tester,
    ) async {
      final trail = BreadcrumbTrail();
      await tester.pumpWidget(
        _host(
          ChatDataPartSlot(
            call: call({
              'ui': {'type': 'card', 'title': 'Build'},
            }, status: ToolCallStatus.error),
          ),
          breadcrumbs: Breadcrumbs.of(trail),
        ),
      );

      expect(find.text('Build'), findsNothing);
      expect(trail.recent, isEmpty);
    });
  });

  group('ingress in a tool call run', () {
    ToolCall call(
      Object? result, {
      ToolCallStatus status = ToolCallStatus.completed,
    }) => ToolCall(
      name: 'plugin_render',
      summary: '',
      resultData: result,
      status: status,
      result: result is Map ? jsonEncode(result) : 'plain',
    );

    testWidgets(
      'the part is under the call and the raw result is not repeated',
      (tester) async {
        final sent = <String>[];
        await tester.pumpWidget(
          _host(
            ToolCallGroup(
              calls: [
                call({
                  'ui': {'type': 'card', 'title': 'Build'},
                }),
              ],
              onPartChoose: (label) async {
                sent.add(label);
                return true;
              },
            ),
          ),
        );

        expect(find.text('Build'), findsOneWidget);

        await tester.tap(find.text('plugin_render'));
        await tester.pumpAndSettle();

        expect(find.text('Result'), findsNothing);
        expect(find.textContaining('"ui"'), findsNothing);
        expect(find.textContaining('"type"'), findsNothing);
        expect(find.text('Build'), findsOneWidget);
      },
    );

    testWidgets('a malformed payload keeps the generic result', (tester) async {
      await tester.pumpWidget(
        _host(
          ToolCallGroup(
            calls: [
              ToolCall(
                name: 'plugin_render',
                summary: '',
                resultData: {
                  'ui': {'type': 'table', 'columns': 'nope'},
                },
                result: '{"ui":{"type":"table","columns":"nope"}}',
              ),
            ],
          ),
        ),
      );

      await tester.tap(find.text('plugin_render'));
      await tester.pumpAndSettle();

      expect(find.text('Result'), findsOneWidget);
    });

    testWidgets('an error call shows no part even with a valid payload', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ToolCallGroup(
            calls: [
              call({
                'ui': {'type': 'card', 'title': 'Build'},
              }, status: ToolCallStatus.error),
            ],
          ),
        ),
      );

      expect(find.text('Build'), findsNothing);
    });

    testWidgets('options in the run send through the run callback', (
      tester,
    ) async {
      final sent = <String>[];
      await tester.pumpWidget(
        _host(
          ToolCallGroup(
            calls: [
              call({
                'ui': {
                  'type': 'options',
                  'prompt': 'Retry?',
                  'options': [
                    {'id': 'retry', 'label': 'Retry'},
                  ],
                },
              }),
            ],
            onPartChoose: (label) async {
              sent.add(label);
              return true;
            },
          ),
        ),
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(sent, ['Retry']);
      expect(find.text('Sent'), findsOneWidget);
    });
  });
}
