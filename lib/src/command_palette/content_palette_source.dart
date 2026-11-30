import 'package:flutter/foundation.dart';

import 'palette_models.dart';
import 'palette_sources.dart';

/// What a screen's source holds right now: whether it has loaded, and the rows
/// it would show. Computed when the palette asks, never cached here.
typedef ContentRows = ({bool loaded, List<PaletteResult> rows});

/// A source over a screen's in-memory list. The screen passes a callback that
/// builds the rows and one for the line it shows while it is still loading.
class ContentPaletteSource extends PaletteSource {
  ContentPaletteSource({
    required this.id,
    required this.loadedRows,
    required this.loadingHint,
    Listenable? changes,
  }) : listenable = changes;

  final ContentRows Function() loadedRows;
  final String Function() loadingHint;
  final Listenable? listenable;

  @override
  final String id;

  @override
  PaletteGroupKind get group => PaletteGroupKind.content;

  @override
  bool get loaded => loadedRows().loaded;

  @override
  Listenable? get changes => listenable;

  @override
  String notLoadedHint() => loaded ? '' : loadingHint();

  @override
  List<PaletteResult> search(String query) => loadedRows().rows;

  @override
  int get cap => 10;
}
