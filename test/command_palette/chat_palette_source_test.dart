import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/thread_search.dart';
import 'package:hermes_app/src/command_palette/chat_palette_source.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';

ThreadSearchHit _hit(String id, String title) => ThreadSearchHit(
  id: id,
  title: title,
  snippet: const [(text: 'the ', match: false), (text: 'release', match: true)],
  updatedAt: DateTime(2026, 1, 1),
  profile: 'default',
);

void main() {
  testWidgets('a query searches through the palette\'s own ThreadSearch', (
    tester,
  ) async {
    final answer = Completer<List<ThreadSearchHit>>();
    var queries = <String>[];
    final search = ThreadSearch((query) {
      queries.add(query);
      return answer.future;
    });
    addTearDown(search.dispose);
    final opened = <String>[];
    final source = ChatPaletteSource(
      threadSearch: search,
      open: (hit) => opened.add(hit.id),
    );

    source.onQueryChanged('rel');
    expect(source.loading, isTrue);
    await tester.pump(const Duration(milliseconds: 350));
    expect(queries, ['rel']);

    answer.complete([_hit('s1', 'Release notes')]);
    await tester.pump();
    expect(source.loading, isFalse);

    final rows = source.search('rel');
    expect(rows, hasLength(1));
    expect(rows.single.kind, PaletteKind.chat);
    expect(rows.single.label, 'Release notes');
    expect(rows.single.detail, 'default');
    expect(rows.single.match, isNotNull);
    rows.single.onRun!();
    expect(opened, ['s1']);
  });

  testWidgets('a blank query sends nothing and keeps no rows', (tester) async {
    var sent = 0;
    final search = ThreadSearch((_) {
      sent++;
      return Future.value(<ThreadSearchHit>[]);
    });
    addTearDown(search.dispose);
    final source = ChatPaletteSource(threadSearch: search, open: (_) {});

    source.onQueryChanged('');
    await tester.pump(const Duration(milliseconds: 350));
    expect(sent, 0);
    expect(source.search(''), isEmpty);
  });

  testWidgets('ending the palette drops the query and its rows', (
    tester,
  ) async {
    final search = ThreadSearch((_) async => [_hit('s1', 'Release notes')]);
    addTearDown(search.dispose);
    final source = ChatPaletteSource(threadSearch: search, open: (_) {});

    source.start();
    source.onQueryChanged('rel');
    await tester.pump(const Duration(milliseconds: 350));
    expect(source.search('rel'), isNotEmpty);

    source.end();
    expect(search.query, isEmpty);
    expect(search.hits, isEmpty);
    expect(source.search('rel'), isEmpty);
  });

  testWidgets('ending drops the query even while protected work is paused', (
    tester,
  ) async {
    var allowed = true;
    final search = ThreadSearch(
      (_) async => [_hit('s1', 'Release notes')],
      canWork: () => allowed,
    );
    addTearDown(search.dispose);
    final source = ChatPaletteSource(threadSearch: search, open: (_) {});

    source.start();
    source.onQueryChanged('rel');
    await tester.pump(const Duration(milliseconds: 350));
    expect(search.query, 'rel');
    expect(search.hits, isNotEmpty);

    // App Lock: protected work is paused, and `end` alone would do nothing.
    allowed = false;
    source.end();
    expect(search.query, isEmpty);
    expect(search.hits, isEmpty);
    expect(source.search('rel'), isEmpty);
  });
}
