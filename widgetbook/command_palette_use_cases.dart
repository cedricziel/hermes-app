import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';
import 'package:hermes_app/src/command_palette/widgets/palette_overlay.dart';
import 'package:hermes_app/src/navigation/keyboard_shortcut_models.dart';
import 'package:widgetbook/widgetbook.dart';

import 'frame.dart';

void _nothing(String _) {}
void _nothingInt(int _) {}

PaletteCopy _copy(BuildContext context) {
  final l10n = context.l10n;
  return PaletteCopy(
    fieldLabel: l10n.paletteFieldLabel,
    hint: l10n.paletteHint,
    commands: l10n.paletteGroupCommands,
    destinations: l10n.paletteGroupDestinations,
    chats: l10n.paletteGroupChats,
    content: l10n.paletteGroupContent,
    noResults: l10n.paletteNoResults,
    noResultsHint: l10n.paletteNoResultsHint,
    footer: l10n.paletteFooter,
    count: l10n.paletteCount,
    cut: l10n.paletteCut,
    notAvailable: l10n.paletteNotAvailable,
  );
}

PaletteResult _command(
  String label, {
  List<ShortcutChord> chords = const [],
  bool enabled = true,
  String? reason,
}) => PaletteResult(
  kind: PaletteKind.command,
  label: label,
  chords: chords,
  enabled: enabled,
  disabledReason: reason,
  onRun: enabled ? () {} : null,
);

PaletteResult _row(PaletteKind kind, String label, {String? detail}) =>
    PaletteResult(kind: kind, label: label, detail: detail, onRun: () {});

final _commands = [
  _command(
    'Unpin',
    chords: const [
      ShortcutChord(['⇧', '⌘', 'P']),
    ],
  ),
  _command('Rename…'),
  _command('Copy Transcript'),
  _command('Archive'),
  _command(
    'Delete…',
    chords: const [
      ShortcutChord(['⌘', '⌫']),
    ],
  ),
  _command(
    'New Chat',
    chords: const [
      ShortcutChord(['⌘', 'N']),
    ],
  ),
  _command(
    'Find…',
    chords: const [
      ShortcutChord(['⌘', 'F']),
    ],
  ),
  _command(
    'Settings…',
    chords: const [
      ShortcutChord(['⌘', ',']),
    ],
  ),
  _command('Keyboard Shortcuts'),
];

Widget _overlay(
  BuildContext context,
  PaletteView view, {
  List<ShortcutChord> opening = const [
    ShortcutChord(['⌘', 'K']),
  ],
  double textScale = 1,
}) {
  final copy = _copy(context);
  return MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: PaletteOverlay(
      view: view,
      copy: copy,
      openingChords: opening,
      onQueryChanged: _nothing,
      onMove: _nothingInt,
      onSelect: _nothingInt,
      onRun: () {},
      onClose: () {},
    ),
  );
}

PaletteView _view({
  String query = '',
  List<PaletteGroup>? groups,
  int? selected = 0,
  bool loading = false,
}) => PaletteView(
  query: query,
  groups:
      groups ?? [PaletteGroup(label: 'Commands', results: _commands, total: 9)],
  selected: selected,
  loading: loading,
);

WidgetbookNode commandPaletteNode() => WidgetbookComponent(
  name: 'PaletteOverlay',
  useCases: [
    for (final useCase in onEachPlatform(
      'Just opened',
      (context) => fill(_overlay(context, _view())),
    ))
      useCase,
    for (final useCase in onEachPlatform(
      'All groups',
      (context) => fill(
        _overlay(
          context,
          _view(
            query: 're',
            groups: [
              PaletteGroup(label: 'Commands', results: _commands, total: 9),
              PaletteGroup(
                label: 'Destinations',
                results: [
                  _row(PaletteKind.destination, 'Schedules'),
                  _row(PaletteKind.destination, 'Kanban'),
                ],
                total: 2,
              ),
              PaletteGroup(
                label: 'Chats',
                results: [
                  PaletteResult(
                    kind: PaletteKind.chat,
                    label: 'Release notes for 0.1.84',
                    detail: 'default',
                    match: const [
                      (text: 'The ', match: false),
                      (text: 'release', match: true),
                      (text: ' script needs one more run.', match: false),
                    ],
                    onRun: () {},
                  ),
                ],
                total: 1,
              ),
              PaletteGroup(
                label: 'Content',
                results: [
                  _row(
                    PaletteKind.boardCard,
                    'Fix the release script',
                    detail: 'Doing',
                  ),
                  _row(
                    PaletteKind.schedule,
                    'Morning brief',
                    detail: 'Tomorrow, 07:00',
                  ),
                ],
                total: 2,
              ),
            ],
          ),
        ),
      ),
    ))
      useCase,
    for (final useCase in onEachPlatform(
      'Disabled command',
      (context) => fill(
        _overlay(
          context,
          _view(
            query: 'delete',
            groups: [
              PaletteGroup(
                label: 'Commands',
                results: [
                  _command(
                    'Delete…',
                    enabled: false,
                    reason: 'Select a chat first',
                  ),
                ],
                total: 1,
              ),
            ],
          ),
        ),
      ),
    ))
      useCase,
    for (final useCase in onEachPlatform(
      'No results',
      (context) => fill(
        _overlay(
          context,
          _view(query: 'zzz', groups: const [], selected: null),
        ),
      ),
    ))
      useCase,
    for (final useCase in onEachPlatform(
      'Chat search in flight',
      (context) => fill(
        _overlay(
          context,
          _view(
            query: 'budget',
            groups: [
              PaletteGroup(label: 'Commands', results: _commands, total: 9),
              const PaletteGroup(label: 'Chats', results: [], total: 0),
            ],
            loading: true,
          ),
        ),
      ),
    ))
      useCase,
    for (final useCase in onEachPlatform(
      'Source not loaded',
      (context) => fill(
        _overlay(
          context,
          _view(
            query: 'release',
            groups: [
              PaletteGroup(label: 'Commands', results: _commands, total: 9),
              const PaletteGroup(
                label: 'Content',
                results: [],
                hints: ['Open Kanban to search its cards.'],
              ),
            ],
          ),
        ),
      ),
    ))
      useCase,
    for (final useCase in onEachPlatform(
      'Group cut',
      (context) => fill(
        _overlay(
          context,
          _view(
            query: 'a',
            groups: [
              PaletteGroup(
                label: 'Commands',
                results: _commands.take(4).toList(),
                total: 24,
              ),
            ],
          ),
        ),
      ),
    ))
      useCase,
    for (final useCase in onEachPlatform(
      'Largest text',
      (context) => fill(_overlay(context, _view(), textScale: 2)),
    ))
      useCase,
    for (final useCase in onEachPlatform(
      'Windows and Linux chord',
      (context) => fill(
        _overlay(
          context,
          _view(),
          opening: const [
            ShortcutChord(['Ctrl', 'K']),
          ],
        ),
      ),
    ))
      useCase,
  ],
);
