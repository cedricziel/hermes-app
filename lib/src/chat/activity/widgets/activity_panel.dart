import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../server_care/widgets/server_attention_dot.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/hermes_theme.dart';
import '../../../widgets/named_icon_button.dart';
import '../../../widgets/state_message.dart';

/// The open chat's activity: Now (live work), Plan and This session
/// (reference), in that order. A section without content is left out.
///
/// Shown in a sheet on phones and as an inspector on wide layouts; [onClose]
/// adds a close button for the sheet. [scrollController] is the sheet's, so
/// dragging the list drags the sheet.
class ActivityPanel extends StatelessWidget {
  const ActivityPanel({
    super.key,
    this.now = const [],
    this.plan,
    this.session = const [],
    this.onClose,
    this.scrollController,
    this.detail,
  });

  /// One agent's detail, drawn in place of the sections. The sections stay
  /// mounted behind it, so going back returns to the same scroll position.
  final Widget? detail;

  final List<Widget> now;
  final Widget? plan;
  final List<Widget> session;
  final VoidCallback? onClose;
  final ScrollController? scrollController;

  bool get isEmpty => now.isEmpty && plan == null && session.isEmpty;

  @override
  Widget build(BuildContext context) {
    final plan = this.plan;
    final onClose = this.onClose;
    final detail = this.detail;
    final l10n = context.l10n;
    final list = Column(
      key: const Key('activity-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.chatActivityButtonShow,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              if (onClose != null)
                NamedIconButton(
                  key: const Key('activity-close'),
                  label: l10n.chatActivityPanelClose,
                  icon: AppIcons.close,
                  onPressed: onClose,
                ),
            ],
          ),
        ),
        Expanded(
          // A handful of cards: built at once, so none is missing offscreen.
          child: SingleChildScrollView(
            controller: scrollController,
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: isEmpty
                  ? [
                      Padding(
                        padding: const EdgeInsets.only(top: 48),
                        child: StateMessage(
                          icon: AppIcons.inspector,
                          title: l10n.chatActivityEmptyTitle,
                          detail: l10n.chatActivityEmptyDetail,
                        ),
                      ),
                    ]
                  : [
                      if (now.isNotEmpty) ...[
                        _SectionTitle(l10n.chatActivitySectionNow),
                        ...now,
                      ],
                      if (plan != null) ...[
                        _SectionTitle(l10n.chatActivitySectionPlan),
                        plan,
                      ],
                      if (session.isNotEmpty) ...[
                        _SectionTitle(l10n.chatActivitySectionSession),
                        ...session,
                      ],
                    ],
            ),
          ),
        ),
      ],
    );
    // The same structure with or without a detail, so the list keeps its
    // scroll position while a detail is open over it.
    return Stack(
      children: [
        Positioned.fill(
          child: Offstage(
            offstage: detail != null,
            // The sheet's growing animation runs on this list's scrollable, so
            // its tickers stay on while a detail covers it.
            // Offstage hides the list but keeps its focus targets.
            child: ExcludeFocus(excluding: detail != null, child: list),
          ),
        ),
        if (detail != null) Positioned.fill(child: detail),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
    child: Semantics(
      header: true,
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: context.hermesColors.subtleText,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
    ),
  );
}

/// Opens the Activity panel, or closes the inspector when it is [open].
///
/// [waiting] counts the requests that need the user. While it is above zero
/// the button wears the attention mark at its top right and its label says
/// how many; the count is never colour alone.
class ActivityButton extends StatelessWidget {
  const ActivityButton({
    super.key,
    required this.open,
    required this.onPressed,
    this.waiting = 0,
  });

  final bool open;
  final VoidCallback onPressed;
  final int waiting;

  @override
  Widget build(BuildContext context) {
    final button = NamedIconButton(
      key: const Key('header-activity'),
      label: waiting > 0
          ? (open
                ? context.l10n.chatActivityButtonHideWaiting(waiting)
                : context.l10n.chatActivityButtonWaiting(waiting))
          : (open
                ? context.l10n.chatActivityButtonHide
                : context.l10n.chatActivityButtonShow),
      icon: AppIcons.inspector,
      isSelected: open,
      onPressed: onPressed,
    );
    if (waiting <= 0) return button;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        button,
        const PositionedDirectional(
          top: 8,
          end: 8,
          child: IgnorePointer(
            key: Key('activity-waiting-marker'),
            child: ServerAttentionDot(),
          ),
        ),
      ],
    );
  }
}
