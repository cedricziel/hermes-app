import 'palette_models.dart';
import 'palette_sources.dart';

/// The sidebar destinations of the shell, as the palette lists them. The
/// shell builds the rows when asked, so a destination the server stopped
/// offering disappears without the palette knowing.
class DestinationPaletteSource extends PaletteSource {
  DestinationPaletteSource({required this.items});

  final List<PaletteResult> Function() items;

  @override
  String get id => 'destinations';

  @override
  PaletteGroupKind get group => PaletteGroupKind.destinations;

  @override
  String notLoadedHint() => '';

  @override
  List<PaletteResult> search(String query) => items();
}
