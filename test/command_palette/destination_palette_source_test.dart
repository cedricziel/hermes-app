import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/command_palette/destination_palette_source.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';

void main() {
  test('reports the destination rows the shell builds when asked', () {
    var rows = <PaletteResult>[
      const PaletteResult(kind: PaletteKind.destination, label: 'Chats'),
    ];
    final source = DestinationPaletteSource(items: () => rows);

    expect(source.group, PaletteGroupKind.destinations);
    expect(source.loaded, isTrue);
    expect(source.notLoadedHint(), isEmpty);
    expect(source.search('chat').single.label, 'Chats');

    rows = [
      ...rows,
      const PaletteResult(kind: PaletteKind.destination, label: 'Kanban'),
    ];
    expect(source.search('ka'), hasLength(2));
  });
}
