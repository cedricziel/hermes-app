import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/drag_out/drag_out_item.dart';
import 'package:hermes_app/src/drag_out/drag_out_source.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/thread_search.dart';
import 'package:hermes_app/src/chat/widgets/mac_chat_more_menu.dart';
import 'package:hermes_app/src/chat/widgets/mac_chat_toolbar.dart';
import 'package:hermes_app/src/chat/widgets/mac_search_results.dart';
import 'package:hermes_app/src/chat/widgets/mac_thread_row.dart';
import 'package:hermes_app/src/chat/widgets/thread_actions_menu.dart';
import 'package:hermes_app/src/chat/widgets/thread_sidebar.dart';
import 'package:hermes_app/src/macos/mac_source_list.dart';
import 'package:hermes_app/src/macos/mac_sidebar.dart';
import 'package:hermes_app/src/shell/shell_navigation.dart';
import 'package:hermes_app/src/macos/mac_toolbar_search_field.dart';
import 'package:hermes_app/src/profiles/widgets/mac_profile_switcher.dart';
import 'package:hermes_app/src/profiles/widgets/mac_profiles_view.dart';
import 'package:hermes_app/src/profiles/widgets/profile_create_failure_banner.dart';
import 'package:hermes_app/src/settings/widgets/mac_account_footer.dart';
import 'package:hermes_app/src/theme/app_icons.dart';
import 'package:hermes_app/src/widgets/adaptive_popup_menu_button.dart';
import 'package:widgetbook/widgetbook.dart';

import 'catalog_auth.dart';
import 'catalog_drag_out_source.dart';
import 'fixtures.dart';
import 'frame.dart';
import 'host.dart';
import 'keyboard_focused.dart';
import 'platform_theme.dart';

/// [child] with the Mac look, whatever the catalog's viewport.
Widget mac(Widget child) => Builder(
  builder: (context) =>
      Theme(data: platformTheme(context, TargetPlatform.macOS), child: child),
);

WidgetbookUseCase _case(String name, Widget Function() build) =>
    WidgetbookUseCase(name: name, builder: (_) => mac(build()));

Widget _row({
  required bool selected,
  String title = 'Plan the release',
  bool busy = false,
}) => MacThreadRow(
  title: title,
  selected: selected,
  busy: busy,
  onTap: () {},
  onArchive: () {},
  menuItems: (context) =>
      macThreadMenuItems(context.l10n, pinned: false, manageable: true),
  onAction: (_) {},
);

/// A menu shown as it opens over a row, for the catalog to look at.
class _OpenMenu extends StatefulWidget {
  const _OpenMenu({required this.items});

  final List<PopupMenuEntry<ThreadAction>> Function(AppLocalizations l10n)
  items;

  @override
  State<_OpenMenu> createState() => _OpenMenuState();
}

class _OpenMenuState extends State<_OpenMenu> {
  final _menu = AdaptiveMenuController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menu.open();
    });
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: AdaptivePopupMenuButton<ThreadAction>(
      controller: _menu,
      icon: const AppIcon(AppIcons.more),
      itemBuilder: (_) => widget.items(context.l10n),
    ),
  );
}

/// The compact toolbar's "…" button with its menu open, as a user sees it
/// after a click: [exportRunning] greys "Export Chat as JSON…".
class _OpenMoreMenu extends StatefulWidget {
  const _OpenMoreMenu({
    this.exportRunning = false,
    this.canCopy = true,
    this.complete = true,
  });

  final bool exportRunning;

  /// Whether a chat is open to copy; Copy Transcript is greyed without one.
  final bool canCopy;

  /// Whether Show Files and the export are offered (an older server has
  /// neither).
  final bool complete;

  @override
  State<_OpenMoreMenu> createState() => _OpenMoreMenuState();
}

class _OpenMoreMenuState extends State<_OpenMoreMenu> {
  final _menu = AdaptiveMenuController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menu.open();
    });
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topRight,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: MacChatMoreMenu(
        controller: _menu,
        onShowFiles: widget.complete ? () {} : null,
        onCopyTranscript: widget.canCopy ? () {} : null,
        exportJson: widget.complete
            ? ExportJsonOffer(onSelected: () {}, enabled: !widget.exportRunning)
            : null,
        onShowConnection: () {},
      ),
    ),
  );
}

WidgetbookNode macSidebarNode() => WidgetbookFolder(
  name: 'macOS sidebar',
  children: [
    WidgetbookComponent(
      name: 'MacSourceListRow',
      useCases: [
        _case(
          'Destinations',
          () => frame(
            Column(
              children: [
                MacSourceListRow(
                  icon: AppIcons.chat,
                  label: 'Chat',
                  selected: true,
                  onTap: () {},
                ),
                MacSourceListRow(
                  icon: AppIcons.kanban,
                  label: 'Kanban',
                  caption: 'All profiles',
                  onTap: () {},
                ),
                MacSourceListRow(
                  icon: AppIcons.scheduleOutlined,
                  label: 'Schedules',
                  onTap: () {},
                ),
              ],
            ),
            maxWidth: 260,
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'MacSidebarSectionHeader',
      useCases: [
        for (final (name, collapsed) in [('Open', false), ('Folded', true)])
          _case(
            name,
            () => frame(
              MacSidebarSectionHeader(
                label: 'Today',
                collapsed: collapsed,
                onToggle: () {},
              ),
              maxWidth: 260,
            ),
          ),
        for (final (name, collapsed) in [('Open', false), ('Folded', true)])
          _case(
            'Keyboard focus, $name',
            () => KeyboardFocused(
              target: const Key('sidebar-section-header'),
              child: frame(
                MacSidebarSectionHeader(
                  key: const Key('sidebar-section-header'),
                  label: 'Today',
                  count: 4,
                  collapsed: collapsed,
                  onToggle: () {},
                ),
                maxWidth: 260,
              ),
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'MacThreadRow',
      useCases: [
        _case('Plain', () => frame(_row(selected: false), maxWidth: 260)),
        _case('Selected', () => frame(_row(selected: true), maxWidth: 260)),
        _case(
          'Long title',
          () => frame(
            _row(
              selected: false,
              title: 'Compare the backup providers for the photo library',
            ),
            maxWidth: 260,
          ),
        ),
        _case(
          'Working',
          () => frame(_row(selected: false, busy: true), maxWidth: 260),
        ),
        _case(
          'Selected and working',
          () => frame(_row(selected: true, busy: true), maxWidth: 260),
        ),
        _case(
          'Draggable to Finder as a .md file (hover shows the name)',
          () => withCatalogDragOut(
            frame(
              DragOut(
                kind: DragOutKind.thread,
                item: () => DragOutFile(
                  name: 'Plan the release.md',
                  read: () async => Uint8List(0),
                ),
                child: _row(selected: false),
              ),
              maxWidth: 260,
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Thread menu',
      useCases: [
        _case(
          'Server thread',
          () => _OpenMenu(
            items: (l10n) =>
                macThreadMenuItems(l10n, pinned: false, manageable: true),
          ),
        ),
        _case(
          'Pinned, with a new window',
          () => _OpenMenu(
            items: (l10n) => macThreadMenuItems(
              l10n,
              pinned: true,
              manageable: true,
              canOpenInNewWindow: true,
            ),
          ),
        ),
        _case(
          'Local draft',
          () => _OpenMenu(
            items: (l10n) =>
                macThreadMenuItems(l10n, pinned: false, manageable: false),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ThreadSidebar (macOS)',
      useCases: [
        WidgetbookUseCase(
          name: 'Sections',
          builder: (_) => Hosted<CatalogAuth>(
            create: () => CatalogAuth(gated: true),
            dispose: (auth) => auth.dispose(),
            builder: (_, auth) => withAppProviders(
              auth,
              mac(
                fill(
                  ThreadSidebar(
                    threads: macThreads,
                    selectedId: 'thread-2',
                    onSelect: (_) {},
                    onNewThread: () {},
                  ),
                  width: 280,
                ),
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Short window',
          builder: (_) => Hosted<CatalogAuth>(
            create: () => CatalogAuth(gated: true),
            dispose: (auth) => auth.dispose(),
            builder: (_, auth) => withAppProviders(
              auth,
              mac(
                MacSidebarScope(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 280,
                      height: 280,
                      child: ThreadSidebar(
                        threads: macThreads,
                        selectedId: 'thread-2',
                        onSelect: (_) {},
                        onNewThread: () {},
                        navigation: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: MacProfileSwitcher(
                                profiles: macProfiles,
                                current: 'work',
                                onSwitch: (_) {},
                                onNewProfile: () {},
                                onManage: () {},
                              ),
                            ),
                            ShellNavigation(
                              destinations: const [
                                (
                                  icon: AppIcons.chat,
                                  selected: AppIcons.chatFilled,
                                  label: 'Chat',
                                  caption: null,
                                ),
                                (
                                  icon: AppIcons.bot,
                                  selected: AppIcons.bot,
                                  label: 'Bots',
                                  caption: null,
                                ),
                                (
                                  icon: AppIcons.kanban,
                                  selected: AppIcons.kanbanFilled,
                                  label: 'Kanban',
                                  caption: 'All profiles',
                                ),
                                (
                                  icon: AppIcons.scheduleOutlined,
                                  selected: AppIcons.schedule,
                                  label: 'Schedules',
                                  caption: null,
                                ),
                                (
                                  icon: AppIcons.person,
                                  selected: AppIcons.person,
                                  label: 'Profiles',
                                  caption: null,
                                ),
                              ],
                              selectedIndex: 0,
                              onSelected: (_) {},
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'MacToolbarSearchField',
      useCases: [
        for (final (name, query, active) in [
          ('Resting', '', false),
          ('Searching', 'backup', true),
        ])
          _case(
            name,
            () => frame(
              MacToolbarSearchField(
                query: query,
                active: active,
                onChanged: (_) {},
                onEnd: () {},
              ),
            ),
          ),
        _case(
          'End search button with keyboard focus',
          () => KeyboardFocused(
            target: const Key('toolbar-search-clear'),
            child: frame(
              MacToolbarSearchField(
                query: 'backup',
                active: true,
                onChanged: (_) {},
                onEnd: () {},
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'MacChatToolbar',
      useCases: [
        for (final (name, width) in [
          ('Large window', 1160.0),
          ('Medium window', 900.0),
          ('Compact window', 680.0),
        ])
          _case(
            name,
            () => Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: Size(width, 760)),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width - 280,
                    child: MacChatToolbar(
                      title: 'Plan the release',
                      subtitle: 'default · claude-sonnet-4',
                      onNewChat: () {},
                      onShowConnection: () {},
                      onCopyTranscript: () {},
                      searchQuery: '',
                      searchActive: false,
                      onSearchBegin: () {},
                      onSearchChanged: (_) {},
                      onSearchEnd: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'MacChatMoreMenu',
      useCases: [
        _case('Idle', () => frame(const _OpenMoreMenu())),
        _case(
          'Export running',
          () => frame(const _OpenMoreMenu(exportRunning: true)),
        ),
        _case(
          'Copy Transcript disabled',
          () => frame(const _OpenMoreMenu(canCopy: false)),
        ),
        _case(
          'Without Show Files and export',
          () => frame(const _OpenMoreMenu(complete: false)),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'MacSearchResults',
      useCases: [
        for (final (name, query, status, hits, recent) in [
          (
            'Recent searches',
            '',
            ThreadSearchStatus.idle,
            <ThreadSearchHit>[],
            ['backup', 'release notes', 'login test'],
          ),
          (
            'Results',
            'backup',
            ThreadSearchStatus.done,
            searchHits,
            <String>[],
          ),
          (
            'All profiles',
            'backup',
            ThreadSearchStatus.done,
            allProfileHits,
            <String>[],
          ),
          (
            'Searching',
            'backup',
            ThreadSearchStatus.loading,
            <ThreadSearchHit>[],
            <String>[],
          ),
          (
            'No results',
            'backup',
            ThreadSearchStatus.done,
            <ThreadSearchHit>[],
            <String>[],
          ),
          (
            'Failed',
            'backup',
            ThreadSearchStatus.failed,
            <ThreadSearchHit>[],
            <String>[],
          ),
        ])
          _case(
            name,
            () => fill(
              MacSearchResults(
                query: query,
                status: status,
                hits: hits,
                recent: recent,
                scope: name == 'All profiles'
                    ? ThreadSearchScope.allProfiles
                    : ThreadSearchScope.profile,
                currentProfile: 'default',
                selectedId: 'thread-2',
                onOpen: (_) {},
                onPickRecent: (_) {},
                onScopeChanged: (_) {},
              ),
              width: 280,
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'MacProfileSwitcher',
      useCases: [
        _case(
          'Default profile',
          () => frame(
            MacProfileSwitcher(
              profiles: macProfiles,
              current: 'default',
              onSwitch: (_) {},
              onNewProfile: () {},
              onManage: () {},
            ),
            maxWidth: 264,
          ),
        ),
        _case('Menu open', () => const _OpenProfileMenu()),
      ],
    ),
    WidgetbookComponent(
      name: 'MacProfilesView',
      useCases: [
        for (final (name, counts) in [
          (
            'Counts loaded',
            {
              ProfileSection.skills: 12,
              ProfileSection.memory: 3,
              ProfileSection.messaging: 1,
              ProfileSection.plugins: 4,
              ProfileSection.mcp: 3,
              ProfileSection.helperModels: 9,
            },
          ),
          ('Counts loading or failed', <ProfileSection, int>{}),
        ])
          _case(
            name,
            // A Mac page: as wide as a window, scrolled on a phone.
            () => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: 860,
                height: 640,
                child: MacProfilesView(
                  profiles: macProfiles,
                  selected: 'work',
                  onSelect: (_) {},
                  counts: counts,
                  onOpen: (_) {},
                ),
              ),
            ),
          ),
        _case(
          'Create failed banner',
          () => frame(
            ProfileCreateFailureBanner(
              message: 'Could not create the profile: the server answered 500.',
              onDismissed: () {},
            ),
            maxWidth: 560,
          ),
        ),
        _case(
          'Create failed, rows kept',
          () => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 860,
              height: 640,
              child: MacProfilesView(
                profiles: macProfiles,
                selected: 'work',
                onSelect: (_) {},
                counts: const {
                  ProfileSection.skills: 12,
                  ProfileSection.memory: 3,
                },
                onOpen: (_) {},
              ),
            ),
          ),
        ),
        _case(
          'Refresh failed, rows kept',
          () => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 860,
              height: 640,
              child: MacProfilesView(
                profiles: macProfiles,
                selected: 'work',
                onSelect: (_) {},
                counts: const {
                  ProfileSection.skills: 12,
                  ProfileSection.memory: 3,
                },
                onOpen: (_) {},
                refreshFailed: true,
                onRetry: () {},
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'MacAccountFooter',
      useCases: [
        for (final (name, signIn) in [
          ('Signed in', true),
          ('No sign-in', false),
        ])
          _case(
            name,
            () => frame(
              MacAccountFooter(
                name: 'Ada Lovelace',
                host: 'hermes.example.com',
                onSettings: () {},
                onConnection: () {},
                onSignOut: signIn ? () {} : null,
              ),
              maxWidth: 264,
            ),
          ),
      ],
    ),
  ],
);

/// The profile switcher with its menu open, for the catalog to look at.
class _OpenProfileMenu extends StatefulWidget {
  const _OpenProfileMenu();

  @override
  State<_OpenProfileMenu> createState() => _OpenProfileMenuState();
}

class _OpenProfileMenuState extends State<_OpenProfileMenu> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final switcher = find(context);
      if (switcher != null) switcher.showButtonMenu();
    });
  }

  PopupMenuButtonState<Object?>? find(BuildContext context) {
    PopupMenuButtonState<Object?>? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is PopupMenuButtonState) {
        found = element.state as PopupMenuButtonState<Object?>;
        return;
      }
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    return found;
  }

  @override
  Widget build(BuildContext context) => frame(
    MacProfileSwitcher(
      profiles: macProfiles,
      current: 'work',
      onSwitch: (_) {},
      onNewProfile: () {},
      onManage: () {},
    ),
    maxWidth: 264,
  );
}
