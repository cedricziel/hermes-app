import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../navigation/keyboard_shortcut_models.dart';
import '../../navigation/widgets/chord_keys.dart';
import '../../theme/app_icons.dart';
import '../../theme/hermes_theme.dart';
import '../../theme/platform_chrome.dart';
import '../../widgets/route_dismissal.dart';
import '../../widgets/state_message.dart';
import '../palette_models.dart';

/// The palette card: one text field over a grouped list of results and a
/// footer with the keys and the count. It is a plain-model widget: it draws
/// [view] and reports what the person asked for; the route owns the
/// controller, the search and the commands.
class PaletteOverlay extends StatefulWidget {
  const PaletteOverlay({
    super.key,
    required this.view,
    required this.copy,
    required this.openingChords,
    required this.onQueryChanged,
    required this.onMove,
    required this.onSelect,
    required this.onRun,
    required this.onClose,
  });

  final PaletteView view;
  final PaletteCopy copy;

  /// The chord that opened the palette, shown while the field is empty.
  final List<ShortcutChord> openingChords;

  final ValueChanged<String> onQueryChanged;
  final ValueChanged<int> onMove;
  final ValueChanged<int> onSelect;
  final VoidCallback onRun;
  final VoidCallback onClose;

  @override
  State<PaletteOverlay> createState() => _PaletteOverlayState();
}

class _PaletteOverlayState extends State<PaletteOverlay> {
  late final _text = TextEditingController();
  late final _focus = FocusNode(debugLabel: 'command-palette-field');
  final _scroll = ScrollController();
  final _rowKeys = <int, GlobalKey>{};
  bool _pendingAnnounce = false;

  @override
  void didUpdateWidget(PaletteOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pendingAnnounce) {
      _pendingAnnounce = false;
      _announce(widget.view);
    }
    if (widget.view.selected != oldWidget.view.selected) {
      _revealSelected();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _move(int delta) {
    _pendingAnnounce = true;
    widget.onMove(delta);
  }

  void _announce(PaletteView view) {
    final result = view.selectedResult;
    if (result == null) return;
    final group = _groupOf(view, result);
    final chord = result.chords.firstOrNull?.text;
    final text = [result.label, ?group, ?chord].join(', ');
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        text,
        Directionality.of(context),
      ).catchError((Object _) {}),
    );
  }

  String? _groupOf(PaletteView view, PaletteResult result) {
    for (final group in view.groups) {
      if (group.results.contains(result)) return group.label;
    }
    return null;
  }

  void _revealSelected() {
    final index = widget.view.selected;
    if (index == null) return;
    final key = _rowKeys[index];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key?.currentContext;
      if (target == null || !mounted) return;
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      unawaited(
        Scrollable.ensureVisible(
          target,
          alignment: 0.5,
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 120),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final chrome = platformChromeOf(context);
    final mac = chrome == PlatformChrome.macos;
    final scheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final radius = BorderRadius.circular(kHermesRadius);
    final maxHeight = size.height * 0.6 < 480 ? size.height * 0.6 : 480.0;

    final card = DismissOnEscape(
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowDown): _PaletteMove(1),
          SingleActivator(LogicalKeyboardKey.arrowUp): _PaletteMove(-1),
          SingleActivator(LogicalKeyboardKey.keyK, meta: true): _PaletteClose(),
          SingleActivator(LogicalKeyboardKey.keyK, control: true):
              _PaletteClose(),
        },
        child: Actions(
          actions: {
            _PaletteMove: CallbackAction<_PaletteMove>(
              onInvoke: (intent) {
                _move(intent.delta);
                return null;
              },
            ),
            _PaletteClose: CallbackAction<_PaletteClose>(
              onInvoke: (_) {
                widget.onClose();
                return null;
              },
            ),
          },
          child: Material(
            color: scheme.surface,
            elevation: mac ? 8 : 3,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: hermesOverlayEdge(scheme),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _field(context, mac: mac),
                  Divider(height: 1, color: scheme.outlineVariant),
                  Flexible(child: _list(context)),
                  if (!widget.view.isEmpty) _footer(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          top: size.height * 0.15,
          left: 16,
          right: 16,
          bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: card,
          ),
        ),
      ),
    );
  }

  Widget _field(BuildContext context, {required bool mac}) {
    final subtle = context.hermesColors.subtleText;
    final empty = widget.view.query.isEmpty;
    return Semantics(
      label: widget.copy.fieldLabel,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, mac ? 6 : 8, 12, mac ? 6 : 8),
        child: Row(
          children: [
            AppIcon(AppIcons.search, size: 18, color: subtle),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const Key('command-palette-field'),
                controller: _text,
                focusNode: _focus,
                autofocus: true,
                textInputAction: TextInputAction.go,
                onChanged: widget.onQueryChanged,
                onSubmitted: (_) => widget.onRun(),
                style: Theme.of(context).textTheme.bodyMedium,
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: widget.copy.hint,
                  hintStyle: TextStyle(color: subtle),
                ),
              ),
            ),
            if (empty) ...[
              const SizedBox(width: 8),
              ExcludeSemantics(
                child: ChordKeys(
                  chords: widget.openingChords,
                  alignment: WrapAlignment.end,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context) =>
      widget.view.isEmpty ? _empty(context) : _results(context);

  Widget _empty(BuildContext context) => StateMessage(
    icon: AppIcons.search,
    title: widget.copy.noResults,
    detail: widget.copy.noResultsHint,
    announceTitle: true,
  );

  Widget _results(BuildContext context) {
    final theme = Theme.of(context);
    final subtle = context.hermesColors.subtleText;
    final selected = widget.view.selected;
    final entries = _entries(context);
    var flat = 0;
    final rows = <Widget>[];
    for (final entry in entries) {
      switch (entry) {
        case _HeaderEntry(:final label):
          rows.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Text(
                label.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: subtle,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          );
        case _HintEntry(:final text):
          rows.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(color: subtle),
              ),
            ),
          );
        case _CutEntry(:final text):
          rows.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(color: subtle),
              ),
            ),
          );
        case _RowEntry(:final result, :final index):
          rows.add(
            _row(
              context,
              result,
              index,
              selected: index == selected,
              key: _rowKeys.putIfAbsent(flat, GlobalKey.new),
            ),
          );
          flat++;
      }
    }
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }

  List<_Entry> _entries(BuildContext context) {
    final entries = <_Entry>[];
    var index = 0;
    for (final group in widget.view.groups) {
      if (group.isEmpty) continue;
      entries.add(_HeaderEntry(group.label));
      for (final result in group.results) {
        entries.add(_RowEntry(result, index++));
      }
      if (group.total > group.results.length) {
        entries.add(_CutEntry(widget.copy.cut(group.results.length)));
      }
      for (final hint in group.hints) {
        entries.add(_HintEntry(hint));
      }
    }
    return entries;
  }

  Widget _row(
    BuildContext context,
    PaletteResult result,
    int index, {
    required bool selected,
    required Key key,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subtle = context.hermesColors.subtleText;
    final group = _groupOf(widget.view, result);
    final chord = result.chords.firstOrNull?.text;
    final label = [
      result.label,
      if (!result.enabled) ?result.disabledReason,
      ?group,
      ?chord,
    ].join(', ');
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Semantics(
        button: true,
        enabled: result.enabled,
        label: label,
        onTap: result.enabled ? () => widget.onSelect(index) : null,
        excludeSemantics: true,
        child: Material(
          color: selected ? scheme.surfaceContainerHighest : Colors.transparent,
          borderRadius: BorderRadius.circular(kHermesRadius - 6),
          child: InkWell(
            // The field above owns keyboard focus and moves the selection; a
            // row is its pointer path and takes no focus of its own.
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(kHermesRadius - 6),
            onTap: () => widget.onSelect(index),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: _rowHeight(context)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Opacity(
                  opacity: result.enabled ? 1 : 0.4,
                  child: Row(
                    children: [
                      AppIcon(_iconFor(result.kind), size: 16, color: subtle),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _label(context, result),
                            if (result.enabled && result.detail != null)
                              Text(
                                result.detail!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: subtle,
                                ),
                              ),
                            if (result.enabled && result.match != null)
                              _matchLine(context, result.match!),
                            if (!result.enabled &&
                                result.disabledReason != null)
                              Text(
                                result.disabledReason!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: subtle,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (result.enabled && result.chords.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        ExcludeSemantics(
                          child: ChordKeys(
                            chords: result.chords,
                            alignment: WrapAlignment.end,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context, PaletteResult result) => Text(
    result.label,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodyMedium,
  );

  Widget _matchLine(BuildContext context, List<PaletteMatch> match) {
    final theme = Theme.of(context);
    final subtle = context.hermesColors.subtleText;
    final style = theme.textTheme.bodySmall?.copyWith(color: subtle);
    return Text.rich(
      TextSpan(
        children: [
          for (final part in match)
            TextSpan(
              text: part.text,
              style: part.match
                  ? style?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    )
                  : style,
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  double _rowHeight(BuildContext context) =>
      switch (platformChromeOf(context)) {
        PlatformChrome.macos => 28,
        PlatformChrome.ios => kAppleMinTapTarget,
        PlatformChrome.material => 48,
      };

  Widget _footer(BuildContext context) {
    final theme = Theme.of(context);
    final subtle = context.hermesColors.subtleText;
    final count = widget.view.rows.length;
    final style = theme.textTheme.bodySmall?.copyWith(color: subtle);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.copy.footer,
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (widget.view.loading) ...[
            const SizedBox(width: 8),
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          ],
          const SizedBox(width: 12),
          Semantics(
            liveRegion: true,
            label: widget.copy.count(count),
            excludeSemantics: true,
            child: ExcludeSemantics(
              child: Text(widget.copy.count(count), style: style),
            ),
          ),
        ],
      ),
    );
  }

  AppIconSet _iconFor(PaletteKind kind) => switch (kind) {
    PaletteKind.command => AppIcons.keyboard,
    PaletteKind.destination => AppIcons.folder,
    PaletteKind.chat => AppIcons.chat,
    PaletteKind.boardCard => AppIcons.kanban,
    PaletteKind.schedule => AppIcons.schedule,
    PaletteKind.skill => AppIcons.sparkle,
    PaletteKind.profile => AppIcons.person,
  };
}

sealed class _Entry {
  const _Entry();
}

class _HeaderEntry extends _Entry {
  const _HeaderEntry(this.label);
  final String label;
}

class _HintEntry extends _Entry {
  const _HintEntry(this.text);
  final String text;
}

class _CutEntry extends _Entry {
  const _CutEntry(this.text);
  final String text;
}

class _RowEntry extends _Entry {
  const _RowEntry(this.result, this.index);
  final PaletteResult result;
  final int index;
}

class _PaletteMove extends Intent {
  const _PaletteMove(this.delta);
  final int delta;
}

class _PaletteClose extends Intent {
  const _PaletteClose();
}
