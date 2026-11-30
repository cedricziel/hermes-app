import 'dart:convert';

import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/parts/chat_data_part.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_card_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_empty_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_facts_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_link_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_options_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_progress_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_slot.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_table_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

import 'frame.dart';

const _card = ChatCardPart(
  title: 'Deploy finished',
  body: 'The build is green on main.',
  facts: [
    ChatDataFact(label: 'Branch', value: 'main'),
    ChatDataFact(label: 'Commit', value: '4f2a9c1'),
  ],
  link: ChatDataLink(url: 'https://example.com/builds/42', title: 'Build 42'),
);

const _options = ChatOptionsPart(
  prompt: 'The deploy needs a database migration. How should it go on?',
  options: [
    ChatDataOption(
      id: 'migrate',
      label: 'Run the migration',
      description: 'Apply it now, then deploy',
    ),
    ChatDataOption(
      id: 'dry-run',
      label: 'Dry run first',
      description: 'Print the statements and stop',
    ),
    ChatDataOption(id: 'stop', label: 'Stop here'),
  ],
);

const _progress = ChatProgressPart(
  label: 'Deploying to production',
  percent: 40,
  steps: [
    ChatDataStep(label: 'Fetch', state: ChatDataStepState.done),
    ChatDataStep(label: 'Build', state: ChatDataStepState.active),
    ChatDataStep(label: 'Ship', state: ChatDataStepState.pending),
  ],
);

const _link = ChatLinkPart(
  link: ChatDataLink(
    url: 'https://example.com/releases/1.4.0',
    title: 'Hermes 1.4.0',
    description: 'Release notes and the download for every platform.',
  ),
);

const _unsafeLink = ChatLinkPart(
  link: ChatDataLink(
    url: 'https://user:secret@example.com/private',
    title: 'A private page',
  ),
);

Future<void> _inert(Uri uri) async {}

/// One part at 320 pt with 2x text, as a small phone shows it.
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

ToolCall _slotCall(Object? ui) => ToolCall(
  name: 'plugin_render',
  summary: '',
  resultData: {'ui': ui},
  result: jsonEncode({'ui': ui}),
);

WidgetbookNode chatDataPartsNode() => WidgetbookFolder(
  name: 'Chat data parts',
  children: [
    WidgetbookComponent(
      name: 'Slot',
      useCases: [
        WidgetbookUseCase(
          name: 'Rendered',
          builder: (_) => frame(
            ChatDataPartSlot(
              call: _slotCall({
                'type': 'card',
                'title': 'Build finished',
                'body': 'The build is green on main.',
              }),
              onChoose: (label) async => true,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'No structured result',
          builder: (_) => frame(
            ChatDataPartSlot(
              call: const ToolCall(
                name: 'plugin_render',
                summary: '',
                resultData: {'ok': true},
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Malformed payload',
          builder: (_) => frame(
            ChatDataPartSlot(
              call: _slotCall({'type': 'table', 'columns': 'nope'}),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Fallback, nothing to show',
          builder: (_) =>
              frame(ChatDataPartSlot(call: _slotCall({'type': 'card'}))),
        ),
        WidgetbookUseCase(
          name: 'No send path',
          builder: (_) => frame(
            ChatDataPartSlot(
              call: _slotCall({
                'type': 'options',
                'prompt': 'Retry the build?',
                'options': [
                  {'id': 'retry', 'label': 'Retry'},
                ],
              }),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Card',
      useCases: [
        WidgetbookUseCase(
          name: 'Complete',
          builder: (_) => frame(
            const ChatDataPartCardView(part: _card, onOpenLink: _inert),
          ),
        ),
        WidgetbookUseCase(
          name: 'Title and body only',
          builder: (_) => frame(
            ChatDataPartCardView(
              part: const ChatCardPart(title: 'Build', body: 'Green'),
              onOpenLink: _inert,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Nothing to show',
          builder: (_) => frame(const ChatDataPartEmptyView()),
        ),
        WidgetbookUseCase(
          name: 'Complete, small phone at 2x text',
          builder: (_) => _Narrow(
            const ChatDataPartCardView(part: _card, onOpenLink: _inert),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Facts',
      useCases: [
        WidgetbookUseCase(
          name: 'Three rows',
          builder: (_) => frame(
            const ChatDataPartFactsView(
              part: ChatFactsPart(
                rows: [
                  ChatDataFact(label: 'Branch', value: 'main'),
                  ChatDataFact(label: 'Commit', value: '4f2a9c1'),
                  ChatDataFact(label: 'Duration', value: '1m 12s'),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Table',
      useCases: [
        WidgetbookUseCase(
          name: 'Three columns',
          builder: (_) => frame(
            const ChatDataPartTableView(
              part: ChatTablePart(
                columns: ['Name', 'Status', 'Duration'],
                rows: [
                  ['build', 'green', '1m 12s'],
                  ['test', 'green', '48s'],
                  ['deploy', 'running', '—'],
                ],
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Eight columns, wide',
          builder: (_) => frame(
            const ChatDataPartTableView(
              part: ChatTablePart(
                columns: ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'],
                rows: [
                  ['1', '2', '3', '4', '5', '6', '7', '8'],
                  [
                    'one long value that keeps scrolling',
                    'b',
                    'c',
                    'd',
                    'e',
                    'f',
                    'g',
                    'h',
                  ],
                ],
              ),
            ),
            maxWidth: 900,
          ),
        ),
        WidgetbookUseCase(
          name: 'Three columns, small phone at 2x text',
          builder: (_) => _Narrow(
            const ChatDataPartTableView(
              part: ChatTablePart(
                columns: ['Name', 'Status', 'Duration'],
                rows: [
                  ['build', 'green', '1m 12s'],
                  ['test', 'green', '48s'],
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Options',
      useCases: [
        WidgetbookUseCase(
          name: 'Unanswered',
          builder: (_) => frame(
            ChatDataPartOptionsView(
              part: _options,
              onSend: (label) async => true,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Answered',
          builder: (_) => frame(
            ChatDataPartOptionsView(
              part: _options,
              onSend: (label) async => true,
              initialChoice: 'Dry run first',
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Cannot be sent from here',
          builder: (_) => frame(const ChatDataPartOptionsView(part: _options)),
        ),
        WidgetbookUseCase(
          name: 'Prompt only',
          builder: (_) => frame(
            const ChatDataPartOptionsView(
              part: ChatOptionsPart(prompt: 'Should I continue?'),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Unanswered, small phone at 2x text',
          builder: (_) => _Narrow(
            ChatDataPartOptionsView(
              part: _options,
              onSend: (label) async => true,
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Progress',
      useCases: [
        WidgetbookUseCase(
          name: 'With a percentage and steps',
          builder: (_) =>
              frame(const ChatDataPartProgressView(part: _progress)),
        ),
        WidgetbookUseCase(
          name: 'Without a percentage',
          builder: (_) => frame(
            const ChatDataPartProgressView(
              part: ChatProgressPart(
                label: 'Waiting for the runner',
                steps: [
                  ChatDataStep(label: 'Fetch', state: ChatDataStepState.done),
                  ChatDataStep(label: 'Build', state: ChatDataStepState.active),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Link',
      useCases: [
        WidgetbookUseCase(
          name: 'A safe page',
          builder: (_) =>
              frame(ChatDataPartLinkView(part: _link, onOpenLink: _inert)),
        ),
        WidgetbookUseCase(
          name: 'An address with credentials',
          builder: (_) => frame(
            ChatDataPartLinkView(part: _unsafeLink, onOpenLink: _inert),
          ),
        ),
        WidgetbookUseCase(
          name: 'Without an opener',
          builder: (_) => frame(const ChatDataPartLinkView(part: _link)),
        ),
      ],
    ),
  ],
);
