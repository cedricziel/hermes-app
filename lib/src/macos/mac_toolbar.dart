import 'package:material_ui/material_ui.dart';

import '../server_care/widgets/server_attention_dot.dart';
import '../shell/shell_navigation.dart';
import '../theme/app_icons.dart';
import '../theme/focus_ring.dart';
import '../theme/hermes_theme.dart';
import '../widgets/adaptive_popup_menu_button.dart';
import '../widgets/named_icon_button.dart';
import 'mac_sidebar.dart';
import 'mac_window.dart';

/// The unified toolbar at the top of a page in a Mac window: 52 points high,
/// a title with an optional subtitle, and [actions] at the trailing edge.
///
/// Where no sidebar sits to its left (the sidebar is hidden, or the window is
/// too narrow for one) it leaves room for the traffic lights and starts with
/// a button that shows the sidebar.
class MacToolbar extends StatelessWidget implements PreferredSizeWidget {
  const MacToolbar({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleBuilder,
    this.leading,
    this.actions = const [],
    this.border = false,
    this.clearTrafficLights = false,
  });

  final String title;
  final String? subtitle;

  /// Wraps the [subtitle], such as in a button that opens a menu.
  final Widget Function(BuildContext context, Widget subtitle)? subtitleBuilder;

  /// A control before the title, such as a back button.
  final Widget? leading;
  final List<Widget> actions;

  /// Draws a hairline under the bar, for a page whose content does not start
  /// with a surface of its own.
  final bool border;

  /// Leaves room for the traffic lights on a page that covers the whole
  /// window, such as one pushed over the sidebar.
  final bool clearTrafficLights;

  @override
  Size get preferredSize => const Size.fromHeight(kMacToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final menu = context.dependOnInheritedWidgetOfExactType<ShellMenu>();
    final sidebar = MacSidebarScope.maybeOf(context);
    final theme = Theme.of(context);
    final bar = MacWindowDragArea(
      child: Container(
        height: kMacToolbarHeight,
        padding: const EdgeInsets.only(right: 12),
        child: Row(
          children: [
            if (menu != null) ...[
              const SizedBox(width: kMacTrafficLightsWidth),
              if (sidebar != null)
                MacSidebarToggle(controller: sidebar)
              else
                MacToolbarButton(
                  key: const Key('shell-menu'),
                  label: MaterialLocalizations.of(context).openAppDrawerTooltip,
                  icon: AppIcons.menu,
                  onPressed: menu.onOpen,
                ),
              const SizedBox(width: 8),
            ] else
              SizedBox(
                width: clearTrafficLights
                    ? kMacTrafficLightsWidth
                    : leading == null
                    ? 20
                    : 12,
              ),
            if (leading case final leading?) ...[
              leading,
              const SizedBox(width: 8),
            ],
            Expanded(
              child: MacToolbarTitle(
                title: title,
                subtitle: subtitle,
                subtitleBuilder: subtitleBuilder,
              ),
            ),
            for (final action in actions) ...[const SizedBox(width: 4), action],
          ],
        ),
      ),
    );
    // The hairline stays outside the drag area: a BoxDecoration claims every
    // point of the bar in hit testing, so a decorated bar would swallow the
    // double-click its drag area answers in the room beside the controls.
    return border
        ? DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: bar,
          )
        : bar;
  }
}

/// A toolbar's title in 13 point bold, with an optional 11 point muted line
/// under it.
class MacToolbarTitle extends StatelessWidget {
  const MacToolbarTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleBuilder,
  });

  final String title;
  final String? subtitle;

  /// Wraps the [subtitle], such as in a button that opens a menu.
  final Widget Function(BuildContext context, Widget subtitle)? subtitleBuilder;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final subtitle = this.subtitle;
    final muted = context.hermesColors.subtleText;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The title reads as the title bar: a double-click on it asks for the
        // system's title bar action like a double-click beside it.
        IgnorePointer(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              height: 1.25,
              color: onSurface,
            ),
          ),
        ),
        // The toolbar is 52 pt high however large the text is, so from 1.5x
        // the second line would not fit; the title keeps its one line.
        if (subtitle != null &&
            MediaQuery.textScalerOf(context).scale(11) <= 11 * 1.5)
          _subtitle(context, subtitle, muted),
      ],
    );
  }

  Widget _subtitle(BuildContext context, String subtitle, Color muted) {
    final text = Text(
      subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11, height: 1.25, color: muted),
    );
    return subtitleBuilder?.call(context, text) ?? IgnorePointer(child: text);
  }
}

/// A borderless 28 point toolbar button with an 18 point icon, as in a Mac
/// app's toolbar. It fills while the pointer is over it, and stays filled
/// while [selected], for a toggle such as an inspector's.
///
/// Its hover text is [label] followed by [shortcut], e.g. "New Task ⌘N";
/// screen readers get [label] alone.
class MacToolbarButton extends StatelessWidget {
  const MacToolbarButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.shortcut,
    this.selected,
    this.marked = false,
    this.busy = false,
  });

  final String label;
  final AppIconSet icon;
  final VoidCallback? onPressed;

  /// The key equivalent shown after the label in the tooltip, e.g. "⌘N".
  final String? shortcut;

  /// Whether a toggle is on; null for a plain button.
  final bool? selected;

  /// Draws the attention mark at the icon's top right; [label] says why.
  final bool marked;

  /// A spinner takes the glyph's place while the action runs.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final shortcut = this.shortcut;
    final button = NamedIconButton(
      label: label,
      tooltip: shortcut == null ? label : '$label $shortcut',
      icon: icon,
      isSelected: selected,
      busy: busy,
      onPressed: onPressed,
      style: macToolbarButtonStyle(context),
    );
    if (!marked) return button;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        button,
        const PositionedDirectional(
          top: 0,
          end: 0,
          child: IgnorePointer(child: ServerAttentionDot()),
        ),
      ],
    );
  }
}

/// The look of a [MacToolbarButton], for a toolbar control built on another
/// button, such as a menu.
ButtonStyle macToolbarButtonStyle(BuildContext context) {
  final onSurface = Theme.of(context).colorScheme.onSurface;
  return IconButton.styleFrom(
        fixedSize: const Size.square(28),
        minimumSize: const Size.square(28),
        padding: EdgeInsets.zero,
        iconSize: 18,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        hoverColor: onSurface.withValues(alpha: 0.06),
        highlightColor: onSurface.withValues(alpha: 0.1),
      )
      .copyWith(
        shape: focusRingShapeOf(
          context,
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
      )
      .copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? onSurface.withValues(alpha: 0.1)
              : null,
        ),
      );
}

/// The 1 by 20 point rule between groups of toolbar buttons.
class MacToolbarSeparator extends StatelessWidget {
  const MacToolbarSeparator({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 20,
    margin: const EdgeInsets.symmetric(horizontal: 4),
    color: Theme.of(context).dividerColor,
  );
}

/// A [MacToolbarButton] that opens a menu.
class MacToolbarMenu<T> extends StatefulWidget {
  const MacToolbarMenu({
    super.key,
    required this.label,
    required this.icon,
    required this.itemBuilder,
    required this.onSelected,
    this.selected,
  });

  final String label;
  final AppIconSet icon;
  final PopupMenuItemBuilder<T> itemBuilder;
  final ValueChanged<T> onSelected;

  /// Whether a filter the menu sets is in effect.
  final bool? selected;

  @override
  State<MacToolbarMenu<T>> createState() => _MacToolbarMenuState<T>();
}

class _MacToolbarMenuState<T> extends State<MacToolbarMenu<T>> {
  final _menu = AdaptiveMenuController();

  @override
  Widget build(BuildContext context) => AdaptivePopupMenuButton<T>(
    controller: _menu,
    tooltip: '',
    padding: EdgeInsets.zero,
    position: PopupMenuPosition.under,
    onSelected: widget.onSelected,
    itemBuilder: widget.itemBuilder,
    child: MacToolbarButton(
      label: widget.label,
      icon: widget.icon,
      selected: widget.selected,
      onPressed: _menu.open,
    ),
  );
}
