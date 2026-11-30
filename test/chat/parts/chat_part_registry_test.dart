import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/parts/chat_data_part.dart';
import 'package:hermes_app/src/chat/parts/chat_part_registry.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_card_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_empty_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_facts_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_link_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_options_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_progress_view.dart';
import 'package:hermes_app/src/chat/parts/widgets/chat_data_part_table_view.dart';

class _Probe extends StatelessWidget {
  const _Probe(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(label);
}

const _card = ChatCardPart(title: 'Build');

void main() {
  group('ChatPartRegistry', () {
    test('the first matching entry that builds wins', () {
      final registry = ChatPartRegistry(
        entries: [
          ChatPartEntry(type: 'card', build: (_) => null),
          ChatPartEntry(type: 'card', build: (_) => const _Probe('second')),
          ChatPartEntry(type: 'card', build: (_) => const _Probe('third')),
          ChatPartEntry(type: 'facts', build: (_) => const _Probe('facts')),
        ],
      );

      final render = registry.build(_card);

      expect(render.fallback, isFalse);
      expect((render.view! as _Probe).label, 'second');
    });

    test('a builder that throws is reported and leaves the next entry in '
        'charge', () {
      final previous = FlutterError.onError;
      final reported = <FlutterErrorDetails>[];
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = previous);
      final registry = ChatPartRegistry(
        entries: [
          ChatPartEntry(type: 'card', build: (_) => throw StateError('boom')),
          ChatPartEntry(type: 'card', build: (_) => const _Probe('next')),
        ],
      );

      expect((registry.build(_card).view! as _Probe).label, 'next');
      expect(reported, hasLength(1));
      expect(reported.single.context.toString(), 'a chat data part');
    });

    test('the fallback runs when no entry takes the part', () {
      final registry = ChatPartRegistry(
        entries: [
          ChatPartEntry(type: 'facts', build: (_) => const _Probe('f')),
        ],
        fallback: () => const _Probe('fallback'),
      );

      final render = registry.build(_card);

      expect(render.fallback, isTrue);
      expect((render.view! as _Probe).label, 'fallback');
    });

    test('a fallback that is not given draws nothing', () {
      final registry = ChatPartRegistry(entries: const []);

      final render = registry.build(_card);

      expect(render.view, isNull);
      expect(render.fallback, isFalse);
    });
  });

  group('standardChatPartRegistry', () {
    final registry = standardChatPartRegistry();

    test('maps every part type to its view', () {
      expect(
        registry.build(const ChatCardPart(title: 'Build')).view,
        isA<ChatDataPartCardView>(),
      );
      expect(
        registry
            .build(const ChatFactsPart(rows: [ChatDataFact(label: 'B')]))
            .view,
        isA<ChatDataPartFactsView>(),
      );
      expect(
        registry.build(const ChatTablePart(columns: ['Name'])).view,
        isA<ChatDataPartTableView>(),
      );
      expect(
        registry.build(const ChatOptionsPart(prompt: 'Retry?')).view,
        isA<ChatDataPartOptionsView>(),
      );
      expect(
        registry.build(const ChatProgressPart(label: 'Deploying')).view,
        isA<ChatDataPartProgressView>(),
      );
      expect(
        registry
            .build(const ChatLinkPart(link: ChatDataLink(url: 'https://e.com')))
            .view,
        isA<ChatDataPartLinkView>(),
      );
    });

    test('a part with nothing to draw falls back to the empty state', () {
      for (final part in <ChatDataPart>[
        const ChatCardPart(),
        const ChatFactsPart(),
        const ChatTablePart(),
        const ChatTablePart(rows: [[]]),
        const ChatOptionsPart(),
        const ChatProgressPart(),
        const ChatLinkPart(),
      ]) {
        final render = registry.build(part);
        expect(render.fallback, isTrue, reason: part.type);
        expect(render.view, isA<ChatDataPartEmptyView>(), reason: part.type);
      }
    });
  });
}
