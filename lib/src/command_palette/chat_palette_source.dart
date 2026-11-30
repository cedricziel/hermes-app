import 'package:flutter/foundation.dart';

import '../chat/chat_models.dart';
import '../chat/thread_search.dart';
import 'palette_models.dart';
import 'palette_sources.dart';

/// The chats the sidebar's session search finds, while the palette is open.
/// It drives its own [ThreadSearch] (the one the controller keeps for the
/// palette, with no saved searches), so the sidebar's field and results stay
/// as they were.
class ChatPaletteSource extends PaletteSource {
  ChatPaletteSource({required this.threadSearch, required this.open});

  final ThreadSearch threadSearch;
  final void Function(ThreadSearchHit hit) open;

  @override
  String get id => 'chats';

  @override
  PaletteGroupKind get group => PaletteGroupKind.chats;

  @override
  String notLoadedHint() => '';

  @override
  Listenable? get changes => threadSearch;

  @override
  bool get loading => threadSearch.status == ThreadSearchStatus.loading;

  @override
  int get cap => 10;

  @override
  void onQueryChanged(String query) => threadSearch.update(query);

  @override
  void start() => threadSearch.begin();

  @override
  void end() {
    threadSearch.end();
    // `end` does nothing while protected work is paused; a query must not
    // survive App Lock and come back under an empty field.
    threadSearch.forget();
  }

  @override
  List<PaletteResult> search(String query) => [
    for (final hit in threadSearch.hits)
      PaletteResult(
        kind: PaletteKind.chat,
        label: hit.title,
        detail: hit.profile,
        match: hit.snippet,
        onRun: () => open(hit),
      ),
  ];
}
