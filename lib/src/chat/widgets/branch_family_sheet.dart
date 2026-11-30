import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/breakpoints.dart';
import '../../theme/focus_ring.dart';
import '../../theme/hermes_theme.dart';
import '../chat_branch_family.dart';

/// The chats a branch family the loaded list proves: the original and its
/// branches, with the open chat marked.
///
/// The list is not a complete family and says so: Hermes stores a branch's
/// parent but no branch number or total, and the thread list is paged. A
/// dialog (macOS or a wide layout) gets a title; a phone sheet does not.
class BranchFamilySheet extends StatelessWidget {
  const BranchFamilySheet({
    super.key,
    required this.family,
    required this.onOpen,
  });

  final BranchFamily family;
  final ValueChanged<BranchFamilyRow> onOpen;

  @override
  Widget build(BuildContext context) {
    final dialog =
        Theme.of(context).platform == TargetPlatform.macOS ||
        isWideLayout(context);
    final l10n = context.l10n;
    final subtle = context.hermesColors.subtleText;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (dialog)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Text(
                  l10n.chatWidgetsBranchFamilyTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            for (final row in family.rows)
              Semantics(
                label: row.current
                    ? l10n.chatWidgetsBranchFamilyCurrentRow(
                        row.title,
                        _kindLabel(l10n, row.kind),
                      )
                    : l10n.chatWidgetsBranchFamilyRow(
                        row.title,
                        _kindLabel(l10n, row.kind),
                      ),
                hint: row.current
                    ? null
                    : l10n.chatWidgetsBranchFamilyOpen(row.title),
                button: !row.current,
                onTap: row.current ? null : () => onOpen(row),
                excludeSemantics: true,
                child: FocusRing(
                  child: ListTile(
                    leading: AppIcon(
                      row.kind == BranchFamilyKind.original
                          ? AppIcons.chat
                          : AppIcons.branch,
                      color: row.current ? null : subtle,
                    ),
                    title: Text(row.title),
                    subtitle: Text(
                      row.current
                          ? l10n.chatWidgetsBranchFamilyKindCurrent(
                              _kindLabel(l10n, row.kind),
                              l10n.chatWidgetsBranchFamilyCurrent,
                            )
                          : _kindLabel(l10n, row.kind),
                    ),
                    trailing: row.current
                        ? AppIcon(AppIcons.check, color: subtle)
                        : null,
                    onTap: row.current ? null : () => onOpen(row),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Text(
                l10n.chatWidgetsBranchFamilyLoadedOnly,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: subtle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _kindLabel(AppLocalizations l10n, BranchFamilyKind kind) =>
    switch (kind) {
      BranchFamilyKind.original => l10n.chatWidgetsBranchFamilyOriginal,
      BranchFamilyKind.branch => l10n.chatWidgetsBranchRowLabel,
    };
