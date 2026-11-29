import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/focus_ring.dart';
import '../../theme/hermes_theme.dart';
import '../../widgets/adaptive_popup_menu_button.dart';
import '../kanban_models.dart';
import 'kanban_board_menu.dart';

/// The board switcher of a Mac toolbar: the open board's name beside the board
/// glyph in a hairline outline, like the toolbar's other pickers. It opens the
/// same menu as the phone's icon-only switcher.
class KanbanBoardSwitcher extends StatelessWidget {
  const KanbanBoardSwitcher({
    super.key,
    required this.boards,
    required this.selected,
    required this.onSelected,
    required this.onNewBoard,
    required this.onManage,
    this.maxWidth = 220,
  });

  final List<KanbanBoardInfo> boards;

  /// The slug of the board on screen.
  final String? selected;
  final ValueChanged<String> onSelected;
  final VoidCallback onNewBoard;
  final VoidCallback onManage;

  /// The widest the pill may be. The toolbar narrows it in a small window so
  /// the trailing actions keep their place.
  final double maxWidth;

  /// The open board's name, or the page's own name while no board is known.
  String _label(AppLocalizations l10n) =>
      boards.where((b) => b.slug == selected).firstOrNull?.name ??
      l10n.kanbanBoardsTitle;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = context.hermesColors.subtleText;
    final label = _label(l10n);
    return Tooltip(
      message: l10n.kanbanBoardSwitch,
      excludeFromSemantics: true,
      child: FocusRing.outside(
        radius: 6,
        child: MergeSemantics(
          child: AdaptivePopupMenuButton<String>(
            tooltip: '',
            padding: EdgeInsets.zero,
            position: PopupMenuPosition.under,
            focusRadius: 6,
            onSelected: (value) => switch (value) {
              kanbanNewBoardValue => onNewBoard(),
              kanbanBoardManageValue => onManage(),
              _ => onSelected(value),
            },
            itemBuilder: (_) => kanbanBoardMenuItems(l10n, boards, selected),
            child: Semantics(
              button: true,
              label: l10n.kanbanBoardSwitch,
              value: label,
              excludeSemantics: true,
              child: Container(
                height: 28,
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  border: Border.all(color: scheme.outlineVariant),
                  borderRadius: BorderRadius.circular(6),
                ),
                // The toolbar gives the pill what it can spare; in a very narrow
                // window the glyph and the chevron would leave the name nothing,
                // so they step out first and the name alone stays, ellipsized.
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final showGlyph = constraints.maxWidth >= 30;
                    final showChevron = constraints.maxWidth >= 44;
                    // A Mac toolbar control is 28 points high; a scaled label
                    // that cannot fit keeps the glyph instead of painting an
                    // empty outline.
                    final showLabel =
                        MediaQuery.textScalerOf(context).scale(12) <= 18;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showGlyph) ...[
                          AppIcon(AppIcons.boardMenu, size: 14, color: muted),
                          if (showLabel) const SizedBox(width: 6),
                        ],
                        if (showLabel)
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        if (showChevron) ...[
                          const SizedBox(width: 4),
                          AppIcon(AppIcons.expandMore, size: 12, color: muted),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
