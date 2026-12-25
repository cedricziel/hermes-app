import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/widgets/adaptive_popup_menu_button.dart';
import 'package:provider/provider.dart';

import '../../widgets/app_banner.dart';
import '../../widgets/platform_refresh.dart';

import '../../app_lock/app_lock_dialog.dart';
import '../../auth/auth_controller.dart';
import '../../macos/mac_commands.dart';
import '../../macos/mac_sidebar.dart';
import '../../memory/memory_waiting_count.dart';
import '../../macos/mac_source_list.dart' show kMacSourceListRowHeight;
import '../../navigation/keyboard_shortcuts.dart';
import '../../notifications/notifications_dialog.dart';
import '../../settings/about_dialog.dart';
import '../../settings/appearance_dialog.dart';
import '../../settings/account_actions.dart';
import '../../settings/settings_dialog.dart';
import '../../settings/widgets/mac_account_footer.dart';
import '../../spotlight/spotlight_dialog.dart';
import '../../spotlight/spotlight_settings.dart';
import '../../theme/app_icons.dart';
import '../../theme/focus_ring.dart';
import '../../theme/hermes_theme.dart';
import '../../theme/platform_chrome.dart';
import '../../voice/calls/portable_call_settings.dart';
import '../../voice/dictation_dialog.dart';
import '../../voice/dictation_settings.dart';
import '../../voice/portable_calls_dialog.dart';
import '../chat_models.dart';
import '../../drag_out/drag_out_item.dart';
import '../../drag_out/drag_out_source.dart';
import '../thread_export.dart';
import '../thread_housekeeping.dart';
import '../thread_search.dart';
import '../thread_sections.dart';
import '../thread_list_preferences.dart';
import 'thread_grouping_controls.dart';
import 'branch_glyph.dart';
import 'mac_search_results.dart';
import 'mac_thread_row.dart';
import 'relative_time.dart';
import 'sidebar_row.dart';
import 'swipeable_thread_row.dart';
import '../../../l10n/l10n.dart';
import '../../server_care/server_care_scope.dart';
import '../../server_care/server_screen.dart';
import '../../server_care/widgets/server_attention_dot.dart';
import 'thread_actions_menu.dart';
import 'thread_search_view.dart';
import 'working_dot.dart';

/// The thread list rail — assistant-ui's `<ThreadList />`: a "New thread"
/// action pinned above a scrollable history, with the active thread picked
/// out by a filled row instead of a border or shadow.
///
/// With [housekeeping], each server-backed thread gets a rename / pin /
/// archive / delete menu (from its button, a long press or a secondary click)
/// and the list asks for its next page when it scrolls to the end.
///
/// With [search], a field above the list searches the sessions, and while it
/// holds text the list shows what it found; a tapped result goes to
/// [onOpenHit]. A Mac window searches from its toolbar instead, and shows the
/// results here while the search is open.
///
/// On macOS the threads sit in sections by when they were last active, under
/// headers that fold them away, as 28pt rows with hover buttons and a Mac
/// context menu.
class ThreadSidebar extends StatelessWidget {
  const ThreadSidebar({
    super.key,
    required this.threads,
    required this.selectedId,
    required this.onSelect,
    required this.onNewThread,
    this.busy = const {},
    this.housekeeping,
    this.search,
    this.onOpenHit,
    this.navigation,
    this.onOpenProfiles,
    this.onOpenMessaging,
    this.onOpenSkills,
    this.onOpenMemory,
    this.memoryWaiting,
    this.onOpenSoul,
    this.onOpenPlugins,
    this.onOpenMcp,
    this.onOpenProviders,
    this.onOpenTools,
    this.onOpenHelperModels,
    this.onOpenInNewWindow,
    this.changeFolderFor,
    this.exportJsonFor,
    this.branchFamilyFor,
    this.searchProfile,
    this.searchFocus,
    this.fullPage = false,
    this.avatarBuilder,
    this.contentBottomPadding = 0,
    this.onRefresh,
    this.refreshFailed = false,
  });

  final List<ChatThread> threads;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback onNewThread;

  /// The ids of threads a turn is running in right now, shown as a small
  /// spinner on their row.
  final Set<String> busy;

  final ThreadHousekeeping? housekeeping;
  final ThreadSearch? search;
  final ValueChanged<ThreadSearchHit>? onOpenHit;

  /// The destinations of the app shell, shown under the app name.
  final Widget? navigation;
  final VoidCallback? onOpenProfiles;
  final VoidCallback? onOpenMessaging;
  final VoidCallback? onOpenSkills;
  final VoidCallback? onOpenMemory;

  /// How many staged memory changes wait, for the Memory entry.
  final int? memoryWaiting;

  /// Opens Personality of the chat's profile; the entry shows only while the
  /// server offers it.
  final VoidCallback? onOpenSoul;
  final VoidCallback? onOpenPlugins;
  final VoidCallback? onOpenMcp;
  final VoidCallback? onOpenProviders;

  /// Opens Tools; the entry shows only while the server offers them.
  final VoidCallback? onOpenTools;
  final VoidCallback? onOpenHelperModels;

  /// Opens a server-backed thread in a window of its own, from its Mac
  /// context menu; the item is left out without it.
  final ValueChanged<ChatThread>? onOpenInNewWindow;

  /// "Change Folder…" of a row's menu, for the chat that can be moved.
  final ChangeFolderOffer? Function(ChatThread thread)? changeFolderFor;

  /// "Export Chat as JSON…" of a Mac row's menu; the touch rows and the other
  /// platforms' row menus do not offer it.
  final ExportJsonOffer? Function(ChatThread thread)? exportJsonFor;

  /// "Branches" of a Mac row's menu, for the chats whose loaded family the
  /// controller can prove; null leaves it out.
  final BranchFamilyOffer? Function(ChatThread thread)? branchFamilyFor;

  /// The profile [search] looks in by default; results from another one name
  /// theirs.
  final String? searchProfile;

  /// Focus for the search field of the iOS and Material sidebar; the Mac
  /// searches from its toolbar.
  final FocusNode? searchFocus;
  final bool fullPage;
  final Widget Function(ChatThread)? avatarBuilder;

  /// Scroll clearance for a floating control over the list or search results.
  final double contentBottomPadding;

  /// Reads the first page of chats again, for a pull down on the list. The
  /// pull is offered on iOS chrome only (iPhone and iPad), and only with
  /// this.
  final Future<void> Function()? onRefresh;

  /// Whether the last pull to refresh failed; a notice above the list says
  /// so until the next one works.
  final bool refreshFailed;

  @override
  Widget build(BuildContext context) => _ThreadListScope(
    builder: (context, preferences) => _build(context, preferences),
  );

  Widget _build(BuildContext context, ThreadListPreferences preferences) {
    final colors = context.hermesColors;
    final search = this.search;
    final mac = platformChromeOf(context) == PlatformChrome.macos;
    return Container(
      color: macSidebarColor(context, colors.sidebar),
      child: SafeArea(
        child: Column(
          children: [
            if (!fullPage)
              macSidebarHeader(context) ??
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Row(
                      children: [
                        AppIcon(
                          AppIcons.hub,
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Pocketwing',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
            if (mac)
              Expanded(child: _macBody(preferences))
            else ...[
              if (!fullPage && navigation != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: navigation,
                ),
                const Divider(height: 17, indent: 16, endIndent: 16),
              ],
              if (!fullPage)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SidebarAction(
                    icon: AppIcons.add,
                    label: context.l10n.chatWidgetsNewChat,
                    tooltip: withChordHint(
                      context,
                      context.l10n.chatWidgetsNewChat,
                      MacCommand.newChat,
                    ),
                    onTap: onNewThread,
                  ),
                ),
              const SizedBox(height: 4),
              if (search != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: ListenableBuilder(
                    listenable: search,
                    builder: (context, _) => ThreadSearchField(
                      query: search.query,
                      onChanged: search.update,
                      focusNode: searchFocus,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Expanded(
                child: search == null
                    ? _threadList(context, preferences)
                    : ListenableBuilder(
                        listenable: search,
                        builder: (context, _) =>
                            search.status == ThreadSearchStatus.idle
                            ? _threadList(context, preferences)
                            : ThreadSearchResults(
                                query: search.query,
                                status: search.status,
                                hits: _markBranches(search.hits),
                                selectedId: selectedId,
                                onOpen: onOpenHit ?? (_) {},
                                bottomPadding: contentBottomPadding,
                              ),
                      ),
              ),
            ],
            if (!mac && !fullPage) ...[
              const Divider(height: 1),
              _MoreSection(
                entries: [
                  if (onOpenProfiles != null)
                    (
                      AppIcons.person,
                      context.l10n.chatDestinationProfiles,
                      onOpenProfiles!,
                    ),
                  if (onOpenSkills != null)
                    (
                      AppIcons.extension,
                      context.l10n.chatDestinationSkills,
                      onOpenSkills!,
                    ),
                  if (onOpenMemory != null)
                    (
                      AppIcons.memory,
                      memoryEntryLabel(context.l10n, memoryWaiting),
                      onOpenMemory!,
                    ),
                  if (onOpenSoul != null)
                    (
                      AppIcons.personality,
                      context.l10n.profilesSoulTitle,
                      onOpenSoul!,
                    ),
                  if (onOpenMessaging != null)
                    (
                      AppIcons.bot,
                      context.l10n.chatDestinationMessaging,
                      onOpenMessaging!,
                    ),
                  if (onOpenPlugins != null)
                    (
                      AppIcons.extension,
                      context.l10n.chatDestinationPlugins,
                      onOpenPlugins!,
                    ),
                  if (onOpenMcp != null)
                    (
                      AppIcons.power,
                      context.l10n.chatDestinationMcpServers,
                      onOpenMcp!,
                    ),
                  if (onOpenProviders != null)
                    (
                      AppIcons.hub,
                      context.l10n.providersListTitle,
                      onOpenProviders!,
                    ),
                  if (onOpenTools != null)
                    (AppIcons.wrench, context.l10n.toolsTitle, onOpenTools!),
                  if (onOpenHelperModels != null)
                    (
                      AppIcons.tune,
                      context.l10n.settingsHelperModelsTitle,
                      onOpenHelperModels!,
                    ),
                ],
              ),
            ],
            if (!fullPage) const AccountFooter(),
          ],
        ),
      ),
    );
  }

  /// The Mac sidebar under its header: the destinations and the threads, or
  /// while a search is open, its results. New Chat and the search field are
  /// in the toolbar there.
  Widget _macBody(ThreadListPreferences preferences) {
    final navigation = this.navigation;
    final body = LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          if (navigation != null)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight > kMacSourceListRowHeight
                    ? constraints.maxHeight - kMacSourceListRowHeight
                    : 0,
              ),
              child: SingleChildScrollView(
                primary: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: navigation,
                ),
              ),
            ),
          Expanded(
            child: _SectionedThreadList(
              avatarBuilder: avatarBuilder,
              preferences: preferences,
              threads: threads,
              selectedId: selectedId,
              onSelect: onSelect,
              busy: busy,
              housekeeping: housekeeping,
              onOpenInNewWindow: onOpenInNewWindow,
              changeFolderFor: changeFolderFor,
              exportJsonFor: exportJsonFor,
              branchFamilyFor: branchFamilyFor,
            ),
          ),
        ],
      ),
    );
    final search = this.search;
    if (search == null) return body;
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) => !search.active
          ? body
          : MacSearchResults(
              query: search.query,
              status: search.status,
              hits: _markBranches(search.hits),
              scope: search.scope,
              recent: search.recent,
              currentProfile: searchProfile,
              selectedId: selectedId,
              onOpen: onOpenHit ?? (_) {},
              onPickRecent: search.update,
              onScopeChanged: search.canSearchAllProfiles
                  ? search.setScope
                  : null,
            ),
    );
  }

  /// [hits] with the branches among the loaded [threads] marked. The search
  /// route does not say which chat is a branch, so a hit of a chat that is not
  /// loaded, or of another profile, shows no glyph.
  List<ThreadSearchHit> _markBranches(List<ThreadSearchHit> hits) {
    final branches = {
      for (final thread in threads)
        if (thread.isBranch) thread.id,
    };
    if (branches.isEmpty) return hits;
    return [
      for (final hit in hits)
        branches.contains(hit.id) &&
                (hit.profile == null || hit.profile == searchProfile)
            ? hit.asBranch()
            : hit,
    ];
  }

  Widget _threadList(BuildContext context, ThreadListPreferences preferences) {
    final onRefresh = this.onRefresh;
    final list = _threadListBody(context, preferences);
    // Pull to refresh is for iOS chrome only (iPhone, iPad); the Mac has
    // View > Reload and the Material platforms keep the list as it is.
    if (onRefresh == null || platformChromeOf(context) != PlatformChrome.ios) {
      return list;
    }
    final l10n = context.l10n;
    return Column(
      children: [
        if (refreshFailed)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: AppBanner(
              tone: AppBannerTone.error,
              title: l10n.chatWidgetsThreadListRefreshFailedTitle,
              detail: l10n.chatWidgetsThreadListRefreshFailedDetail,
            ),
          ),
        Expanded(
          child: PlatformRefresh(
            onRefresh: onRefresh,
            semanticsLabel: l10n.chatWidgetsThreadListRefreshing,
            child: list,
          ),
        ),
      ],
    );
  }

  Widget _threadListBody(
    BuildContext context,
    ThreadListPreferences preferences,
  ) {
    if (fullPage && threads.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: platformChromeOf(context) == PlatformChrome.ios
              ? const AlwaysScrollableScrollPhysics()
              : null,
          children: [
            SizedBox(
              height: constraints.maxHeight,
              child: Center(child: Text(context.l10n.chatWidgetsNoChats)),
            ),
          ],
        ),
      );
    }
    if (platformChromeOf(context).isApple ||
        preferences.grouping == ThreadGrouping.folder) {
      return _SectionedThreadList(
        avatarBuilder: avatarBuilder,
        threads: threads,
        selectedId: selectedId,
        onSelect: onSelect,
        busy: busy,
        housekeeping: this.housekeeping,
        onOpenInNewWindow: onOpenInNewWindow,
        changeFolderFor: changeFolderFor,
        exportJsonFor: exportJsonFor,
        branchFamilyFor: branchFamilyFor,
        preferences: preferences,
        bottomPadding: contentBottomPadding,
      );
    }
    final housekeeping = this.housekeeping;
    final showMore = housekeeping != null && housekeeping.hasMore;
    return Column(
      children: [
        _ThreadListHeading(preferences: preferences),
        Expanded(
          child: ListView.builder(
            physics: platformChromeOf(context) == PlatformChrome.ios
                ? const AlwaysScrollableScrollPhysics()
                : null,
            padding: EdgeInsets.fromLTRB(8, 0, 8, contentBottomPadding),
            itemCount: threads.length + (showMore ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == threads.length) {
                return _ShowMoreRow(
                  key: ValueKey(threads.length),
                  loading: housekeeping!.loadingMore,
                  onLoad: housekeeping.loadMore,
                );
              }
              final thread = threads[index];
              return SidebarThreadRow(
                key: ValueKey('thread-${thread.id}'),
                avatar: avatarBuilder?.call(thread),
                thread: thread,
                selected: thread.id == selectedId,
                busy: busy.contains(thread.id) || thread.isReplying,
                onTap: () => onSelect(thread.id),
                housekeeping: thread.remote ? housekeeping : null,
                branch: thread.isBranch,
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A flat, full-width row for an action or destination in the sidebar.
class SidebarAction extends StatelessWidget {
  const SidebarAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.expanded,
    this.tooltip,
  });

  /// Hover text, such as the label with its keyboard shortcut.
  final String? tooltip;

  final AppIconSet icon;
  final String label;
  final VoidCallback onTap;

  /// Fills the row, as for the open destination.
  final bool selected;

  /// Whether the section this row opens is open; null for a plain action.
  final bool? expanded;

  @override
  Widget build(BuildContext context) {
    final row = Semantics(
      button: true,
      selected: selected,
      expanded: expanded,
      child: Material(
        color: selected
            ? Theme.of(context).colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.7)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: FocusRing(
          radius: 6,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  AppIcon(icon, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final tooltip = this.tooltip;
    return tooltip == null
        ? row
        : Tooltip(message: tooltip, excludeFromSemantics: true, child: row);
  }
}

/// Profiles, skills, memory, messaging, plugins, MCP servers, tools and helper
/// models
/// behind one row, so the thread list keeps the height.
class _MoreSection extends StatefulWidget {
  const _MoreSection({required this.entries});

  final List<(AppIconSet, String, VoidCallback)> entries;

  @override
  State<_MoreSection> createState() => _MoreSectionState();
}

class _MoreSectionState extends State<_MoreSection> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          const Divider(height: 1),
          SidebarAction(
            icon: _open ? AppIcons.expandMore : AppIcons.chevronRight,
            label: context.l10n.chatWidgetsMore,
            expanded: _open,
            onTap: () => setState(() => _open = !_open),
          ),
          if (_open)
            for (final (icon, label, onTap) in widget.entries)
              SidebarAction(icon: icon, label: label, onTap: onTap),
        ],
      ),
    );
  }
}

/// A thread in the phone, iPad and Material sidebar: a [SidebarRow] with its
/// title, a pin, a working dot and, outside iOS, the thread's menu button.
class SidebarThreadRow extends StatefulWidget {
  const SidebarThreadRow({
    super.key,
    required this.thread,
    required this.selected,
    required this.busy,
    required this.onTap,
    this.housekeeping,
    this.avatar,
    this.branch = false,
  });

  final Widget? avatar;

  /// Whether the chat was branched from another: a 14 pt glyph before the
  /// title, and "Branch" in its label.
  final bool branch;
  final ChatThread thread;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;
  final ThreadHousekeeping? housekeeping;

  @override
  State<SidebarThreadRow> createState() => _SidebarThreadRowState();
}

class _SidebarThreadRowState extends State<SidebarThreadRow> {
  final _actions = GlobalKey<ThreadActionsButtonState>();

  ChatThread get _thread => widget.thread;

  void _openMenu() => _actions.currentState?.open();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtle = context.hermesColors.subtleText;
    final housekeeping = widget.housekeeping;
    final ios = platformChromeOf(context) == PlatformChrome.ios;
    final touch = isTouchPlatform(context);
    final swipeable = ios && housekeeping != null;
    final inlineButton = housekeeping != null && !ios;
    final row = Semantics(
      hint: relativeTimeLabel(context.l10n, _thread.updatedAt),
      child: SidebarRow(
        selected: widget.selected,
        onTap: widget.onTap,
        onLongPress: inlineButton ? _openMenu : null,
        onSecondaryTap: inlineButton ? _openMenu : null,
        padding: ios
            ? const EdgeInsets.symmetric(horizontal: 10)
            : touch
            ? EdgeInsets.fromLTRB(10, 0, inlineButton ? 0 : 10, 0)
            : EdgeInsets.fromLTRB(
                10,
                inlineButton ? 2 : 9,
                inlineButton ? 2 : 10,
                inlineButton ? 2 : 9,
              ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: touch ? minTapTargetOf(context) : 0,
          ),
          child: Row(
            children: [
              if (widget.avatar != null) ...[
                widget.avatar!,
                const SizedBox(width: 8),
              ],
              if (_thread.pinned) ...[
                AppIcon(AppIcons.pin, size: 12, color: subtle),
                const SizedBox(width: 4),
              ],
              if (widget.branch) const BranchGlyph(),
              Expanded(
                child: branchTitled(
                  context,
                  branch: widget.branch,
                  title: _thread.title,
                  child: Text(
                    _thread.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: widget.selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              if (widget.busy) ...[
                const WorkingDot(),
                const SizedBox(width: 4),
              ],
              if (inlineButton)
                ThreadActionsButton(
                  key: _actions,
                  thread: _thread,
                  housekeeping: housekeeping,
                  dense: true,
                ),
            ],
          ),
        ),
      ),
    );
    if (!swipeable) return row;
    return SwipeableThreadRow(
      title: _thread.title,
      pinned: _thread.pinned,
      canonical: _thread.isCanonicalBotChat,
      onAction: (action) => runThreadAction(
        context,
        action,
        thread: _thread,
        housekeeping: housekeeping,
      ),
      child: row,
    );
  }
}

class _SectionedThreadList extends StatefulWidget {
  const _SectionedThreadList({
    required this.preferences,
    required this.threads,
    required this.selectedId,
    required this.onSelect,
    required this.busy,
    required this.housekeeping,
    required this.onOpenInNewWindow,
    this.changeFolderFor,
    this.exportJsonFor,
    this.branchFamilyFor,
    this.avatarBuilder,
    this.bottomPadding = 0,
  });

  final ThreadListPreferences preferences;
  final List<ChatThread> threads;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final Set<String> busy;
  final ThreadHousekeeping? housekeeping;
  final ValueChanged<ChatThread>? onOpenInNewWindow;
  final ChangeFolderOffer? Function(ChatThread thread)? changeFolderFor;
  final ExportJsonOffer? Function(ChatThread thread)? exportJsonFor;
  final BranchFamilyOffer? Function(ChatThread thread)? branchFamilyFor;
  final Widget Function(ChatThread)? avatarBuilder;
  final double bottomPadding;

  @override
  State<_SectionedThreadList> createState() => _SectionedThreadListState();
}

class _SectionedThreadListState extends State<_SectionedThreadList> {
  @override
  Widget build(BuildContext context) {
    final sections = MacSidebarScope.sectionsOf(context);
    if (sections == null) return _list(context);
    return ListenableBuilder(
      listenable: sections,
      builder: (context, _) => _list(context, sections),
    );
  }

  Widget _list(BuildContext context, [MacSidebarSections? sections]) {
    final preferences = widget.preferences;
    final folder = preferences.grouping == ThreadGrouping.folder;
    bool folded(String id) => folder || sections == null
        ? preferences.isCollapsed(id)
        : sections.isCollapsed(id);
    void toggle(String id) => folder || sections == null
        ? preferences.toggle(id)
        : sections.toggle(id);
    final groups = folder
        ? groupThreadsByFolder(context.l10n, widget.threads)
        : [
            for (final group in groupThreads(
              widget.threads,
              now: DateTime.now(),
            ))
              (
                id: group.kind.name,
                label: threadSectionLabel(context.l10n, group.kind),
                threads: group.threads,
              ),
          ];
    final housekeeping = widget.housekeeping;
    final items = <Object>[
      if (groups.isEmpty) preferences,
      for (final group in groups) ...[
        group,
        if (!folded(group.id)) ...group.threads,
      ],
      if (housekeeping != null && housekeeping.hasMore) housekeeping,
    ];
    return ListView.builder(
      physics: platformChromeOf(context) == PlatformChrome.ios
          ? const AlwaysScrollableScrollPhysics()
          : null,
      padding: EdgeInsets.fromLTRB(8, 0, 8, widget.bottomPadding),
      itemCount: items.length,
      itemBuilder: (context, index) => switch (items[index]) {
        final FolderThreadSection group => ThreadSectionHeading(
          key: ValueKey('thread-section-${folder ? group.id : group.label}'),
          label: group.label,
          grouping: preferences.grouping,
          count: folder && group.id != 'pinned' ? group.threads.length : null,
          collapsed: folded(group.id),
          onToggle: () => toggle(group.id),
          onGroupingChanged: index == 0 ? preferences.choose : null,
        ),
        final ThreadListPreferences preferences => _ThreadListHeading(
          preferences: preferences,
        ),
        final ChatThread thread => _row(context, thread),
        _ => _ShowMoreRow(
          key: ValueKey(widget.threads.length),
          loading: housekeeping!.loadingMore,
          onLoad: housekeeping.loadMore,
        ),
      },
    );
  }

  Widget _row(BuildContext context, ChatThread thread) {
    if (platformChromeOf(context) != PlatformChrome.macos) {
      return SidebarThreadRow(
        key: ValueKey('thread-${thread.id}'),
        avatar: widget.avatarBuilder?.call(thread),
        thread: thread,
        selected: thread.id == widget.selectedId,
        busy: widget.busy.contains(thread.id) || thread.isReplying,
        onTap: () => widget.onSelect(thread.id),
        housekeeping: thread.remote ? widget.housekeeping : null,
        branch: thread.isBranch,
      );
    }
    final housekeeping = thread.remote ? widget.housekeeping : null;
    final onOpenInNewWindow = widget.onOpenInNewWindow;
    final changeFolder = widget.changeFolderFor?.call(thread);
    final exportJson = widget.exportJsonFor?.call(thread);
    final branches = widget.branchFamilyFor?.call(thread);
    void run(ThreadAction action) {
      if (action == ThreadAction.changeFolder) {
        changeFolder?.onSelected();
        return;
      }
      if (action == ThreadAction.branches) {
        branches?.onSelected();
        return;
      }
      runThreadAction(
        context,
        action,
        thread: thread,
        housekeeping: housekeeping,
        onOpenInNewWindow: onOpenInNewWindow,
        exportJson: exportJson,
      );
    }

    final row = MacThreadRow(
      avatar: widget.avatarBuilder?.call(thread),
      title: thread.title,
      selected: thread.id == widget.selectedId,
      busy: widget.busy.contains(thread.id) || thread.isReplying,
      relativeTime: relativeTime(context.l10n, thread.updatedAt),
      branch: thread.isBranch,
      onTap: () => widget.onSelect(thread.id),
      onArchive: housekeeping == null ? null : () => run(ThreadAction.archive),
      menuItems: (context) => macThreadMenuItems(
        context.l10n,
        pinned: thread.pinned,
        canonical: thread.isCanonicalBotChat,
        manageable: housekeeping != null,
        canOpenInNewWindow: onOpenInNewWindow != null && thread.remote,
        canBranch: (housekeeping?.canBranch ?? false) && thread.remote,
        changeFolder: changeFolder,
        exportJson: exportJson,
        branches: branches,
      ),
      onAction: run,
    );
    return DragOut(
      key: ValueKey('thread-${thread.id}'),
      kind: DragOutKind.thread,
      item: () => threadDragItem(thread, housekeeping),
      child: row,
    );
  }
}

/// The end of a list with more pages. It loads the next one as soon as it
/// scrolls into view; the button is for when that fails. Keyed by the list's
/// length so each page gets a fresh row that loads again if it is still in
/// view.
class _ShowMoreRow extends StatefulWidget {
  const _ShowMoreRow({super.key, required this.loading, required this.onLoad});

  final bool loading;
  final VoidCallback onLoad;

  @override
  State<_ShowMoreRow> createState() => _ShowMoreRowState();
}

class _ShowMoreRowState extends State<_ShowMoreRow> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onLoad());
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Center(
        child: widget.loading
            ? const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              )
            : TextButton(
                onPressed: widget.onLoad,
                child: Text(context.l10n.chatWidgetsShowMore),
              ),
      ),
    );
  }
}

/// The signed-in user with the account menu. A Mac window shows
/// [MacAccountFooter], whose Settings… gathers the settings dialogs.
class AccountFooter extends StatelessWidget {
  const AccountFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final identity = auth.identity;
    final user = identity == null
        ? null
        : (identity.displayName.isNotEmpty
              ? identity.displayName
              : identity.email);
    if (platformChromeOf(context) == PlatformChrome.macos) {
      final baseUrl = auth.baseUrl;
      final host = baseUrl == null
          ? context.l10n.chatWidgetsThreadSidebarNotConnected
          : (Uri.tryParse(baseUrl)?.authority ?? baseUrl);
      return MacAccountFooter(
        name: user,
        host: host,
        onSettings: () => showSettingsDialog(context),
        onConnection: () => showConnectionDetails(context),
        onSignOut: (auth.status?.authRequired ?? false)
            ? () => confirmSignOut(context, auth)
            : null,
      );
    }
    final label =
        user ??
        auth.baseUrl ??
        context.l10n.chatWidgetsThreadSidebarNotConnected;
    final mark = serverAttentionMarkOf(context);

    return Padding(
      padding: const EdgeInsets.all(8),
      child: MergeSemantics(
        child: Semantics(
          button: true,
          label: serverMarkAccountLabel(context.l10n, mark),
          child: Tooltip(
            message: context.l10n.settingsAccount,
            excludeFromSemantics: true,
            child: AdaptivePopupMenuButton<String>(
              tooltip: '',
              offset: const Offset(0, -8),
              position: PopupMenuPosition.over,
              onSelected: (value) {
                if (value == 'sign-out') auth.signOut();
                if (value == 'change-server') auth.changeServer();
                if (value == 'appearance') showAppearanceDialog(context);
                if (value == 'notifications') showNotificationsDialog(context);
                if (value == 'reasoning') showReasoningDialog(context);
                if (value == 'dictation') showDictationDialog(context);
                if (value == 'voice-calls') showPortableCallsDialog(context);
                if (value == 'app-lock') showAppLockDialog(context);
                if (value == 'spotlight') showSpotlightDialog(context);
                if (value == 'about') showAppAboutDialog(context);
                if (value == 'connection') showConnectionDetails(context);
                if (value == 'server') {
                  showServerScreen(context, source: 'menu');
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  enabled: false,
                  child: Text(
                    auth.baseUrl ?? '',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'appearance',
                  child: Text(context.l10n.settingsAppearanceTitle),
                ),
                PopupMenuItem(
                  value: 'notifications',
                  child: Text(context.l10n.settingsNotifications),
                ),
                PopupMenuItem(
                  value: 'reasoning',
                  child: Text(context.l10n.settingsReasoning),
                ),
                if (DictationSettings.offered)
                  PopupMenuItem(
                    value: 'dictation',
                    child: Text(context.l10n.settingsDictation),
                  ),
                if (PortableCallSettings.offeredOn(defaultTargetPlatform) &&
                    _hasCallSettings(context))
                  PopupMenuItem(
                    value: 'voice-calls',
                    child: Text(context.l10n.settingsVoiceCalls),
                  ),
                if (SpotlightSettings.offered)
                  PopupMenuItem(
                    value: 'spotlight',
                    child: Text(context.l10n.settingsSpotlight),
                  ),
                PopupMenuItem(
                  value: 'app-lock',
                  child: Text(context.l10n.chatDestinationAppLock),
                ),
                PopupMenuItem(
                  value: 'connection',
                  child: Text(context.l10n.serverCareConnectionDetails),
                ),
                if (serverCareOffered(context))
                  PopupMenuItem(
                    value: 'server',
                    child: ServerMenuItemLabel(
                      label: mark.showsDot
                          ? context.l10n.serverCareMenuItemNeedsAttention
                          : context.l10n.serverCareTitle,
                      needsAttention: mark.showsDot,
                    ),
                  ),
                PopupMenuItem(
                  value: 'about',
                  child: Text(context.l10n.settingsAboutTitle),
                ),
                if (auth.status?.authRequired ?? false)
                  PopupMenuItem(
                    value: 'sign-out',
                    child: Text(context.l10n.chatDestinationSignOut),
                  ),
                PopupMenuItem(
                  value: 'change-server',
                  child: Text(context.l10n.chatDestinationChangeServer),
                ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Row(
                  children: [
                    ServerAttentionBadge(
                      show: mark.showsDot,
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        child: AppIcon(
                          AppIcons.person,
                          size: 15,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    AppIcon(
                      AppIcons.more,
                      size: 16,
                      color: context.hermesColors.subtleText,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThreadListScope extends StatefulWidget {
  const _ThreadListScope({required this.builder});

  final Widget Function(BuildContext, ThreadListPreferences) builder;

  @override
  State<_ThreadListScope> createState() => _ThreadListScopeState();
}

class _ThreadListScopeState extends State<_ThreadListScope> {
  ThreadListPreferences? _preferences;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preferences ??= ThreadListPreferences(
      platform: Theme.of(context).platform.name,
    )..load();
  }

  @override
  void dispose() {
    _preferences?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _preferences!,
    builder: (context, _) => widget.builder(context, _preferences!),
  );
}

class _ThreadListHeading extends StatelessWidget {
  const _ThreadListHeading({required this.preferences});

  final ThreadListPreferences preferences;

  @override
  Widget build(BuildContext context) => ThreadSectionHeading(
    label: context.l10n.chatChatsTitle,
    grouping: preferences.grouping,
    onGroupingChanged: preferences.choose,
  );
}

/// Whether this app provides the voice calls switch, which a widget test or a
/// catalog host may leave out.
bool _hasCallSettings(BuildContext context) {
  try {
    context.read<PortableCallSettings>();
    return true;
  } on ProviderNotFoundException {
    return false;
  }
}
