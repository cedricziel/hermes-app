import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/adaptive_popup_menu_button.dart';
import '../kanban_models.dart';

/// What a task card's context menu asks for.
enum KanbanCardAction {
  open,
  select,
  moveTo,
  assign,
  priority,
  model,
  complete,
  block,
  archive,
  delete,
  copyId,
}

/// A card's actions as the platform's context menu: a secondary click opens it
/// at the pointer, and a long press opens it at the card. [child] is the card,
/// whose own tap still opens the task.
///
/// A plain-model widget: it knows the [task] and whether selection mode is on,
/// and reports the chosen [KanbanCardAction] through [onAction].
class KanbanCardMenu extends StatefulWidget {
  const KanbanCardMenu({
    super.key,
    required this.task,
    required this.onAction,
    required this.child,
    this.selecting = false,
    this.initiallyOpen = false,
  });

  final KanbanTask task;
  final ValueChanged<KanbanCardAction> onAction;
  final Widget child;

  /// Selection mode is on, so the card cannot start it again.
  final bool selecting;

  /// Opens the menu once the card is on screen, for the catalog.
  final bool initiallyOpen;

  @override
  State<KanbanCardMenu> createState() => _KanbanCardMenuState();
}

class _KanbanCardMenuState extends State<KanbanCardMenu> {
  final _menu = AdaptiveMenuController();

  @override
  void initState() {
    super.initState();
    if (widget.initiallyOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _menu.open();
      });
    }
  }

  List<PopupMenuEntry<KanbanCardAction>> _items(BuildContext context) {
    final l10n = context.l10n;
    final task = widget.task;
    return [
      AdaptiveMenuItem(
        value: KanbanCardAction.open,
        child: Text(l10n.kanbanCardMenuOpen),
      ),
      if (!widget.selecting)
        AdaptiveMenuItem(
          value: KanbanCardAction.select,
          child: Text(l10n.kanbanCardMenuSelect),
        ),
      const PopupMenuDivider(),
      AdaptiveMenuItem(
        value: KanbanCardAction.moveTo,
        child: Text(l10n.kanbanTaskMoveTo),
      ),
      AdaptiveMenuItem(
        value: KanbanCardAction.assign,
        child: Text(l10n.kanbanBulkAssignTitle),
      ),
      AdaptiveMenuItem(
        value: KanbanCardAction.priority,
        child: Text(l10n.kanbanBulkPriorityTitle),
      ),
      AdaptiveMenuItem(
        value: KanbanCardAction.model,
        child: Text(l10n.kanbanTaskModel),
      ),
      const PopupMenuDivider(),
      if (task.status != 'done')
        AdaptiveMenuItem(
          value: KanbanCardAction.complete,
          child: Text(l10n.kanbanTaskComplete),
        ),
      if (task.status != 'blocked')
        AdaptiveMenuItem(
          value: KanbanCardAction.block,
          child: Text(l10n.kanbanTaskBlock),
        ),
      const PopupMenuDivider(),
      AdaptiveMenuItem(
        value: KanbanCardAction.archive,
        child: Text(l10n.kanbanArchive),
      ),
      AdaptiveMenuItem(
        value: KanbanCardAction.delete,
        destructive: true,
        child: Text(l10n.kanbanDelete),
      ),
      const PopupMenuDivider(),
      AdaptiveMenuItem(
        value: KanbanCardAction.copyId,
        child: Text(l10n.kanbanCardMenuCopyId),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (details) => _menu.open(at: details.globalPosition),
        onLongPress: () => _menu.open(),
        child: widget.child,
      ),
      Positioned(
        left: 0,
        top: 0,
        // The anchor gives the platform's menu a place to open from without
        // taking the card's taps or a tab stop of its own.
        child: ExcludeFocus(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: AdaptivePopupMenuButton<KanbanCardAction>(
                controller: _menu,
                onSelected: widget.onAction,
                tooltip: '',
                itemBuilder: _items,
                child: const SizedBox.square(dimension: 1),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
