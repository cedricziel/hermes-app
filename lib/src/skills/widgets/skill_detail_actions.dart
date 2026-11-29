import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/grouped_list.dart';

class SkillDetailActions extends StatelessWidget {
  const SkillDetailActions({
    super.key,
    required this.enabled,
    required this.editable,
    required this.contentReady,
    required this.canUninstall,
    required this.busy,
    required this.locked,
    required this.locking,
    required this.onToggle,
    required this.onLock,
    required this.onEdit,
    required this.onAskDelete,
    required this.onUninstall,
  });
  final bool enabled,
      editable,
      contentReady,
      canUninstall,
      busy,
      locked,
      locking;
  final ValueChanged<bool> onToggle, onLock;
  final VoidCallback onEdit, onAskDelete, onUninstall;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return GroupedSection(
      footer: !editable && !canUninstall ? l10n.skillsLimitedSkillFooter : null,
      children: [
        GroupedSwitchRow(
          title: 'Enabled',
          subtitle: 'The agent may load this skill',
          value: enabled,
          onChanged: onToggle,
          onTap: () => onToggle(!enabled),
        ),
        GroupedSwitchRow(
          key: const ValueKey('skill-lock'),
          title: l10n.skillsLockTitle,
          subtitle: l10n.skillsLockSubtitle,
          subtitleMaxLines: 2,
          value: locked,
          onChanged: locking ? null : onLock,
          onTap: locking ? null : () => onLock(!locked),
        ),
        if (editable) ...[
          GroupedRow(
            title: 'Edit',
            enabled: contentReady,
            onTap: contentReady ? onEdit : null,
          ),
          GroupedRow(
            title: 'Ask agent to delete',
            destructive: true,
            chevron: false,
            onTap: onAskDelete,
          ),
        ] else if (canUninstall)
          GroupedRow(
            title: 'Uninstall',
            destructive: true,
            chevron: false,
            enabled: !busy,
            onTap: busy ? null : onUninstall,
          ),
      ],
    );
  }
}
