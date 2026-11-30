import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/focus_ring.dart';
import '../../theme/platform_chrome.dart';
import '../../widgets/grouped_list.dart';
import '../../widgets/state_message.dart';
import '../../widgets/trailing_action_fit.dart';
import '../../widgets/whats_the_difference_link.dart';
import '../hermes_skills_repository.dart';
import '../hub_update.dart';
import '../skills_controller.dart';
import 'skill_badges.dart';

/// The installed skills of a profile, one inset group per category, each
/// skill a switch row that opens the skill. [onCheckForUpdates] and
/// [onUpdateHubSkills] add a group at the end that checks and updates the hub
/// skills; null leaves the group out.
class InstalledSkillsList extends StatelessWidget {
  const InstalledSkillsList({
    super.key,
    required this.groups,
    required this.onOpen,
    required this.onToggle,
    required this.onClearFilters,
    this.onCheckForUpdates,
    this.onUpdateHubSkills,
    this.hubUpdates = const [],
    this.checkingUpdates = false,
    this.updatesFailed = false,
    this.updatesChecked = false,
    this.updatesSupported = true,
    this.updating = false,
    this.onWhatsTheDifference,
    this.header,
  });

  final List<SkillGroup> groups;
  final ValueChanged<HermesSkill> onOpen;
  final void Function(HermesSkill skill, bool enabled) onToggle;

  /// Shown when the search and filter leave nothing.
  final VoidCallback onClearFilters;
  final VoidCallback? onCheckForUpdates;
  final VoidCallback? onUpdateHubSkills;

  /// Hub-installed skills with an upstream update.
  final List<SkillHubUpdate> hubUpdates;
  final bool checkingUpdates;
  final bool updatesFailed;
  final bool updatesChecked;
  final bool updatesSupported;

  /// Whether a hub job runs, which keeps the update action closed.
  final bool updating;

  /// Opens the explanation of tools, skills, plugins and MCP servers; the link
  /// that ends the list. Null leaves it out.
  final VoidCallback? onWhatsTheDifference;

  /// A group above the first category, such as the skill curator. The screen
  /// leaves it out while a search or filter is active.
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (groups.isEmpty) {
      return StateMessage(
        title: 'No skills match.',
        action: TextButton(
          onPressed: onClearFilters,
          child: const Text('Clear filters'),
        ),
      );
    }
    final header = this.header;
    final onCheckForUpdates = this.onCheckForUpdates;
    final onUpdateHubSkills = this.onUpdateHubSkills;
    final onWhatsTheDifference = this.onWhatsTheDifference;
    final showsUpdates = onCheckForUpdates != null || onUpdateHubSkills != null;
    return GroupedListView(
      children: [
        ?header,
        for (final group in groups)
          GroupedSection(
            header: categoryLabel(group.category),
            children: [
              for (final skill in group.skills)
                GroupedSwitchRow(
                  key: ValueKey('skill-${skill.name}'),
                  title: skill.name,
                  subtitle: skillSubtitle(l10n, skill),
                  subtitleMaxLines: 2,
                  value: skill.enabled,
                  onChanged: (v) => onToggle(skill, v),
                  onTap: () => onOpen(skill),
                ),
            ],
          ),
        if (showsUpdates)
          SkillUpdatesSection(
            updates: hubUpdates,
            checking: checkingUpdates,
            failed: updatesFailed,
            checked: updatesChecked,
            supported: updatesSupported,
            updating: updating,
            onCheck: onCheckForUpdates,
            onUpdate: onUpdateHubSkills,
          ),
        if (onWhatsTheDifference != null)
          WhatsTheDifferenceFooter(onTap: onWhatsTheDifference),
      ],
    );
  }
}

/// A category as a group's header: "apple" reads "Apple".
String categoryLabel(String category) =>
    _brandedCategories[category.toLowerCase()] ??
    (category.isEmpty
        ? category
        : category[0].toUpperCase() + category.substring(1));

const _brandedCategories = {
  'devops': 'DevOps',
  'github': 'GitHub',
  'gitlab': 'GitLab',
  'mlops': 'MLOps',
  'macos': 'macOS',
  'ios': 'iOS',
};

/// "Read Apple Notes · Bundled · Locked · used 14 times".
String skillSubtitle(AppLocalizations l10n, HermesSkill skill) => [
  if (skill.description.isNotEmpty) skill.description,
  skillSourceLabel(l10n, skill.source),
  if (skill.locked) l10n.skillsLockedInList,
  if (skill.usage > 0) l10n.skillsScreenUsed(skill.usage),
].join(' · ');

/// The group that checks the hub skills for updates and runs the update job:
/// a row on iOS and Material, and on macOS a "Hub skills" row with a bordered
/// button.
class SkillUpdatesSection extends StatelessWidget {
  const SkillUpdatesSection({
    super.key,
    this.updates = const [],
    this.checking = false,
    this.failed = false,
    this.checked = false,
    this.supported = true,
    this.updating = false,
    this.onCheck,
    this.onUpdate,
  });

  final List<SkillHubUpdate> updates;
  final bool checking;
  final bool failed;
  final bool checked;
  final bool supported;
  final bool updating;

  /// Null hides the check row.
  final VoidCallback? onCheck;

  /// Null hides the update action.
  final VoidCallback? onUpdate;

  /// The Mac's small bordered button: the theme's label style at 12 pt.
  static ButtonStyle _macButtonStyle(BuildContext context) =>
      OutlinedButton.styleFrom(
        minimumSize: const Size(0, 22),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontSize: 12),
      ).copyWith(
        shape: focusRingShapeOf(
          context,
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final canUpdate = onUpdate != null && !updating && !checking;
    final showsUpdates = updates.isNotEmpty;
    final action = _action(context, l10n, canUpdate: canUpdate);
    return GroupedSection(
      header: showsUpdates ? l10n.skillsUpdatesAvailable(updates.length) : null,
      footer: l10n.skillsUpdatesFooter,
      children: [
        for (final update in updates)
          GroupedRow(
            key: ValueKey('skill-update-${update.name}'),
            title: update.name,
            subtitle: update.source.isEmpty
                ? null
                : l10n.skillsUpdatesFrom(update.source),
            chevron: false,
          ),
        ?action,
        if (supported && checked && !showsUpdates && !checking && !failed)
          GroupedRow(
            title: l10n.skillsUpdatesCheckAgain,
            chevron: false,
            onTap: onCheck,
          ),
      ],
    );
  }

  Widget? _action(
    BuildContext context,
    AppLocalizations l10n, {
    required bool canUpdate,
  }) {
    if (checking) {
      return _stateRow(l10n.skillsUpdatesChecking, spin: true);
    }
    if (failed) {
      return _stateRow(l10n.skillsUpdatesCheckFailed, onTap: onCheck);
    }
    if (updates.isNotEmpty) {
      if (onUpdate == null) return null;
      return _actionRow(
        context,
        l10n.skillsUpdatesUpdateAll,
        onTap: canUpdate ? onUpdate : null,
      );
    }
    if (!supported) {
      if (onUpdate == null) return null;
      return _actionRow(
        context,
        l10n.skillsUpdatesUpdateAll,
        onTap: canUpdate ? onUpdate : null,
      );
    }
    if (checked) return _stateRow(l10n.skillsUpdatesUpToDate);
    if (onCheck == null) return null;
    return _actionRow(
      context,
      l10n.skillsUpdatesCheck,
      onTap: onCheck,
      macLabel: l10n.skillsCheckForUpdatesMac,
    );
  }

  Widget _stateRow(String label, {VoidCallback? onTap, bool spin = false}) {
    final spinner = SizedBox.square(
      dimension: 18,
      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
    );
    return GroupedRow(
      title: label,
      leading: spin ? spinner : null,
      onTap: onTap,
      chevron: false,
    );
  }

  Widget _actionRow(
    BuildContext context,
    String label, {
    required VoidCallback? onTap,
    String? macLabel,
  }) {
    return switch (platformChromeOf(context)) {
      PlatformChrome.macos => LayoutBuilder(
        builder: (context, box) {
          final title = context.l10n.skillsUpdatesHubTitle;
          final buttonLabel = macLabel ?? label;
          final style = _macButtonStyle(context);
          return GroupedRow(
            title: title,
            separateTrailing: true,
            trailingBelow: trailingActionStacks(
              context,
              width: box.maxWidth,
              title: title,
              actionLabel: buttonLabel,
              buttonStyle: style,
            ),
            trailing: OutlinedButton(
              onPressed: onTap,
              style: style,
              child: Text(buttonLabel),
            ),
          );
        },
      ),
      PlatformChrome.ios => GroupedRow(
        title: label,
        onTap: onTap,
        chevron: false,
      ),
      PlatformChrome.material => GroupedRow(
        title: label,
        leading: const AppIcon(AppIcons.refresh),
        onTap: onTap,
        chevron: false,
      ),
    };
  }
}
