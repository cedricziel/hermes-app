part of 'chat_screen.dart';

/// Responsive chat layout and the compact list/detail navigator.
extension _ChatScreenLayout on _ChatScreenState {
  Widget _buildScreen(BuildContext context) {
    final chat = _chat;
    final branchFamilies = chat.branchFamilies();
    final shellMenu = ShellMenu.button(context);
    final shellBar = buildChatAppBar(
      context,
      leading: shellMenu,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.l10n.chatChatsTitle),
          if (_chat.profile != null)
            Text(
              _recipient.label,
              style: Theme.of(context).textTheme.labelSmall,
            ),
        ],
      ),
      actions: [
        NamedIconButton(
          label: context.l10n.chatWidgetsNewMessage,
          tooltip: withChordHint(
            context,
            context.l10n.chatWidgetsNewMessage,
            MacCommand.newChat,
          ),
          icon: AppIcons.compose,
          onPressed: _newThread,
        ),
      ],
    );
    if (chat.loadingThreads) {
      return Scaffold(
        appBar: shellBar,
        body: const Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    if (chat.threadsFailed) {
      return Scaffold(
        appBar: shellBar,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(context.l10n.chatChatsLoadFailed),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: chat.loadThreads,
                child: Text(context.l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
    }
    _mac = platformChromeOf(context) == PlatformChrome.macos;
    final macSidebar = hasMacSidebar(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide =
            macSidebar || isWideLayout(context, width: constraints.maxWidth);
        _wide = isWide;
        final selected = chat.selectedThread;
        _toolCallExpansion.follow(
          profile: chat.profile,
          chat: selected,
          chatId: selected?.id,
        );
        _partReceipts.follow(profile: chat.profile, chatId: chat.selectedId);
        final bot = selected?.botContext;
        // The server may lack the Personality routes; the first read that finds
        // them missing hides the entry for the connection.
        final soulOffered = _skills != null && soulShown(context);
        final showFiles = selected != null && filesShown(context)
            ? () => _showFiles(FilesOpenedFrom.header)
            : null;
        // Where the open chat runs, as a line under its title; none for a
        // chat that does not exist yet (its row is above the composer).
        final folderLine = selected != null && workspacesOffered(chat)
            ? folderLineBuilder(chat, selected)
            : null;
        _latestReply.follow(chat, selected);
        final titleBelow = !isWide && chatTitleBelowBar(context);
        final barTitle =
            bot?.title ?? selected?.title ?? context.l10n.chatNewMessageTitle;
        final showNewChatFab =
            !isWide && platformChromeOf(context) == PlatformChrome.ios;
        ThreadSidebar buildSidebar({
          Widget? navigation,
          bool fullPage = false,
        }) => ThreadSidebar(
          fullPage: fullPage,
          contentBottomPadding: fullPage && showNewChatFab
              ? NewChatFab.listBottomPadding
              : 0,
          avatarBuilder: (_) => _avatar(24),
          navigation: navigation,
          changeFolderFor: _changeFolderOffer,
          exportJsonFor: _exportJsonOffer,
          branchFamilyFor: (thread) =>
              _branchFamilyOffer(thread, branchFamilies[thread.id]),
          onOpenInNewWindow: _windows == null
              ? null
              : (thread) => unawaited(_openInWindow(thread)),
          threads: chat.threads
              .where((thread) => !thread.isCanonicalBotChat)
              .toList(),
          selectedId: chat.selectedId,
          onSelect: _pickInSidebar,
          onNewThread: _newThread,
          onRefresh: () async {
            await chat.pullRefreshThreadList();
          },
          refreshFailed: chat.threadListRefreshFailed,
          busy: chat.activeThreads,
          housekeeping: chat.housekeeping,
          search: chat.search,
          onOpenHit: _openHit,
          searchFocus: _searchFocus,
          searchProfile: chat.profile,
          onOpenProfiles: _profiles == null ? null : _openProfiles,
          onOpenMessaging: _messaging == null ? null : _openMessaging,
          onOpenSkills: _skills == null ? null : _openSkills,
          onOpenMemory: _skills == null ? null : _openMemory,
          memoryWaiting: _memoryWaiting?.waiting,
          onOpenSoul: soulOffered ? _openSoul : null,
          onOpenPlugins: _plugins == null ? null : _openPlugins,
          onOpenMcp: _mcp == null ? null : _openMcp,
          onOpenProviders: _providersOffered
              ? () => _openProviders(ProvidersEntry.sidebar)
              : null,
          onOpenTools: _toolsOffered ? _openTools : null,
          onOpenHelperModels: _models == null ? null : _openHelperModels,
        );

        final toolbar = workingToolbarSubtitle(
          chat,
          selected,
          profile: chat.profile,
          model: _toolbarModelId(),
        );
        final compactMessenger = !isWide && !_mac;
        final macSplit = isWide && _mac;
        final search = chat.search;
        final threadView = Provider<ReadAloud?>.value(
          value: _readAloud,
          child: boundChatThreadView(
            chat: chat,
            // The recipient can be chosen only before the first message; an
            // ongoing chat belongs to its profile, which the header shows.
            recipientChip:
                selected != null &&
                    (selected.remote || selected.messages.isNotEmpty)
                ? null
                : ProfileRecipientChip(
                    profile: _recipient,
                    state: _recipientState,
                    avatars: _avatars,
                    onTap: _changeRecipient,
                    onRetry: _loadRecipients,
                    onSetup: _openProfiles,
                  ),
            onSetupModel: _setupModel,
            screen: _screen,
            onOpenScreen: () => _openViewer('preview'),
            onShowAgentDetails: _showAgentDetails,
            toolCallExpansion: _toolCallExpansion,
            toolValueBudget: _toolValueBudget,
            onPartChoose: _partsSendable ? _sendPartChoice : null,
            partReceipts: _partReceipts,
            needsYou: _needsYou,
            // The inspector lists the same items, so it replaces the line
            // (a phone's sheet covers the chat, so there the line stays); the
            // Mac toolbar's subtitle takes its place on macOS.
            onOpenActivity: _mac || (isWide && _activityOpen)
                ? null
                : () => _toggleActivity(source: 'line'),
            thread: selected,
            draftHandedBack: _ChatScreenCheckpoints(this)._showsHandBack,
            greetingName: context.select<AuthController, String?>(
              (auth) => auth.identity?.displayName,
            ),
            sendTarget: () => (_chat.profile, _chat.selectedId),
            composerController: _composerController,
            composerFocus: _composerFocus,
            dictation: _voiceCall?.ended == false
                ? null
                : _dictation?.controller,
            voiceRecording: _voiceCall?.ended == false ? null : _voiceRecording,
            attachments: _attachments,
            attachmentSource: _attachmentSource,
            onAddAttachments: _addAttachments,
            onRemoveAttachment: (file) =>
                _rebuild(() => _attachments.remove(file)),
            onOpenPromptLibrary: _promptLibrary == null
                ? null
                : _openPromptLibrary,
            onSend: _send,
            slashCommands: _slashCommands,
            commandRunning:
                _slashSending || _queueSending || !_recipientSendAllowed,
            starterPrompts: _showsWelcome ? _starterPrompts() : null,
            welcomeCard: _showsWelcome ? _welcomeCard() : null,
            onCheckProviders: _providersOffered ? _checkProviders : null,
            onPickStarter: _pickStarter,
            latestReply: _latestReply,
            editable: true,
            branchable: true,
            onEditPrompt: selected == null
                ? null
                : (id, plan) => _editPromptAt(selected, id, plan),
            workingDirectoryRow: BoundWorkingDirectoryRow(chat: chat),
            branchNotice: selected == null
                ? null
                : BoundBranchNotice(chat: chat, thread: selected),
            jumps: _findJump,
            findBar: _findOpen && selected != null
                ? ConversationFindPanel(
                    messages: selected.messages,
                    olderMessagesNotLoaded: chat.hasOlder(selected.id),
                    historyNotLoaded: chat.historyStatusOf(selected) != null,
                    onJump: _findJump.to,
                    onClose: _closeFind,
                  )
                : null,
            workspaceNotice: selected == null
                ? null
                : BoundFolderMismatchNotice(chat: chat, thread: selected),
            header: !isWide
                // At a large text size the phone's folder line leaves the bar
                // and becomes a full-width row under it.
                ? (folderLine != null && workingDirectoryLineBelowBar(context)
                      ? folderLine(context, belowBar: true)
                      : null)
                : _mac
                ? ListenableBuilder(
                    listenable: search ?? const AlwaysStoppedAnimation(0),
                    builder: (context, _) => MacChatToolbar(
                      avatar: _avatar(),
                      title: bot?.title ?? selected?.title ?? 'Pocketwing',
                      subtitle: toolbar.subtitle,
                      subtitleBuilder: toolbar.subtitleBuilder,
                      onNewChat: _newThread,
                      onShowConnection: _showConnection,
                      activityOpen: _activityOpen,
                      activityWaiting: _needsYou.count,
                      onToggleActivity: selected == null
                          ? null
                          : _toggleActivity,
                      onCopyTranscript: selected == null
                          ? null
                          : () => _copyTranscript(selected),
                      exportJson: _exportJsonOffer(selected),
                      onShowFiles: showFiles,
                      callButton: _macCallButton,
                      folderButton: workspacesOffered(chat)
                          ? BoundFolderToolbarButton(
                              chat: chat,
                              thread: selected,
                            )
                          : null,
                      searchQuery: search?.query ?? '',
                      searchActive: search?.active ?? false,
                      searchFocus: _searchFocus,
                      onSearchBegin: _beginSearch,
                      onSearchChanged: search?.update ?? (_) {},
                      onSearchSubmitted: search?.remember,
                      onSearchEnd: search?.end ?? () {},
                    ),
                  )
                : ChatHeader(
                    thread: selected,
                    avatar: _avatar(),
                    displayTitle: bot?.title,
                    housekeeping: chat.housekeeping,
                    onShowConnection: _showConnection,
                    onNewChat: _newThread,
                    callButton: _callButton,
                    onShowFiles: showFiles,
                    exportJson: _exportJsonOffer(selected),
                    branches: _branchFamilyOffer(
                      selected,
                      branchFamilies[selected?.id],
                    ),
                    folderLine: folderLine,
                    activityOpen: _activityOpen,
                    activityWaiting: _needsYou.count,
                    onToggleActivity: selected == null ? null : _toggleActivity,
                  ),
          ),
        );

        final content = isWide
            ? InspectorLayout(
                content: threadView,
                shown: _activityOpen && selected != null,
                inspector: BoundActivityPanel(
                  chat: chat,
                  thread: selected,
                  screen: _screen,
                  onEnlargeScreen: () => _openViewer('card'),
                  checkpointsAndContext: true,
                  selection: _agentSelection,
                ),
                panelKey: const Key('activity-inspector'),
                onDismissOverlay: _toggleActivity,
              )
            : threadView;

        final scaffold = Scaffold(
          key: _scaffoldKey,
          drawer: isWide || compactMessenger
              ? null
              : Drawer(
                  width: 280,
                  child: buildSidebar(navigation: widget.navigation),
                ),
          appBar: isWide
              ? null
              : buildChatAppBar(
                  context,
                  leading: compactMessenger
                      ? BackButton(onPressed: _showChats)
                      : null,
                  title: titleBelow
                      ? null
                      : Row(
                          children: [
                            _avatar(),
                            const SizedBox(width: 8),
                            Expanded(
                              child:
                                  folderLine != null &&
                                      bot == null &&
                                      !workingDirectoryLineBelowBar(context)
                                  ? folderLine(
                                      context,
                                      belowBar: false,
                                      title: barTitle,
                                    )
                                  : Text(
                                      barTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                            ),
                          ],
                        ),
                  bottom: titleBelow
                      ? chatTitleBelowBarRow(
                          context,
                          text: barTitle,
                          avatar: _avatar(),
                        )
                      : null,
                  actions: [
                    ?_callButton,
                    if (selected != null)
                      NamedIconButton(
                        key: const Key('header-find'),
                        label: context.l10n.chatFindOpen,
                        tooltip: withChordHint(
                          context,
                          context.l10n.chatFindOpen,
                          MacCommand.findInConversation,
                        ),
                        icon: AppIcons.search,
                        onPressed: _toggleFind,
                      ),
                    if (selected != null && selected.remote)
                      ThreadActionsButton(
                        key: const Key('header-thread-actions'),
                        thread: selected,
                        housekeeping: chat.housekeeping,
                        includeCopyTranscript: true,
                        onShowFiles: showFiles,
                        changeFolder: _changeFolderOffer(selected),
                        exportJson: _exportJsonOffer(selected),
                        branches: _branchFamilyOffer(
                          selected,
                          branchFamilies[selected.id],
                        ),
                      ),
                    if (selected != null)
                      ActivityButton(
                        open: false,
                        waiting: _needsYou.count,
                        onPressed: _toggleActivity,
                      ),
                    NewChatButton(onPressed: _newThread),
                  ],
                ),
          body: macSplit
              ? MacSplitView(
                  sidebar: buildSidebar(navigation: widget.navigation),
                  content: content,
                )
              : Row(
                  children: [
                    if (isWide)
                      SizedBox(
                        width: 280,
                        child: buildSidebar(navigation: widget.navigation),
                      ),
                    if (isWide) const VerticalDivider(width: 1),
                    Expanded(child: content),
                  ],
                ),
        );
        if (compactMessenger) {
          final phone = NavigatorPopHandler<Object?>(
            onPopWithResult: (_) => _showChats(),
            child: Navigator(
              key: _conversationNavigator,
              pages: [
                MaterialPage<void>(
                  key: const ValueKey('chats-home'),
                  child: Scaffold(
                    key: _chatsScaffoldKey,
                    drawer: Drawer(
                      child: ShellSidebar(
                        navigation: Column(
                          children: [
                            if (widget.navigation != null) widget.navigation!,
                            if (_profiles != null)
                              SidebarAction(
                                icon: AppIcons.person,
                                label: context.l10n.chatDestinationProfiles,
                                onTap: _openProfiles,
                              ),
                            if (_skills != null)
                              SidebarAction(
                                icon: AppIcons.extension,
                                label: context.l10n.chatDestinationSkills,
                                onTap: _openSkills,
                              ),
                            if (_skills != null)
                              SidebarAction(
                                icon: AppIcons.memory,
                                label: memoryEntryLabel(
                                  context.l10n,
                                  _memoryWaiting?.waiting,
                                ),
                                onTap: _openMemory,
                              ),
                            if (soulOffered)
                              SidebarAction(
                                icon: AppIcons.personality,
                                label: context.l10n.profilesSoulTitle,
                                onTap: _openSoul,
                              ),
                            if (_messaging != null)
                              SidebarAction(
                                icon: AppIcons.bot,
                                label: context.l10n.chatDestinationMessaging,
                                onTap: _openMessaging,
                              ),
                            if (_plugins != null)
                              SidebarAction(
                                icon: AppIcons.extension,
                                label: context.l10n.chatDestinationPlugins,
                                onTap: _openPlugins,
                              ),
                            if (_mcp != null)
                              SidebarAction(
                                icon: AppIcons.power,
                                label: context.l10n.chatDestinationMcpServers,
                                onTap: _openMcp,
                              ),
                            if (_providersOffered)
                              SidebarAction(
                                icon: AppIcons.hub,
                                label: context.l10n.providersListTitle,
                                onTap: () =>
                                    _openProviders(ProvidersEntry.drawer),
                              ),
                            if (_toolsOffered)
                              SidebarAction(
                                icon: AppIcons.wrench,
                                label: context.l10n.toolsTitle,
                                onTap: _openTools,
                              ),
                            if (_models != null)
                              SidebarAction(
                                icon: AppIcons.tune,
                                label: context.l10n.settingsHelperModelsTitle,
                                onTap: _openHelperModels,
                              ),
                          ],
                        ),
                      ),
                    ),
                    appBar: buildChatAppBar(
                      context,
                      title: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(context.l10n.chatChatsTitle),
                          if (_chat.profile != null)
                            Text(
                              _recipient.label,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                        ],
                      ),
                      leading: NamedIconButton(
                        key: const Key('shell-menu'),
                        label: MaterialLocalizations.of(context)
                            .openAppDrawerTooltip,
                        icon: AppIcons.menu,
                        onPressed: () =>
                            _chatsScaffoldKey.currentState?.openDrawer(),
                      ),
                      actions: [
                        NamedIconButton(
                          label: context.l10n.chatWidgetsNewMessage,
                          tooltip: withChordHint(
                            context,
                            context.l10n.chatWidgetsNewMessage,
                            MacCommand.newChat,
                          ),
                          icon: AppIcons.compose,
                          onPressed: _newThread,
                        ),
                      ],
                    ),
                    body: buildSidebar(fullPage: true),
                    floatingActionButton: showNewChatFab
                        ? NewChatFab(onPressed: _newThread)
                        : null,
                  ),
                ),
                if (_detailOpen)
                  MaterialPage<void>(
                    key: const ValueKey('conversation-detail'),
                    child: scaffold,
                  ),
              ],
              onDidRemovePage: (page) {
                if (page.key == const ValueKey('conversation-detail') &&
                    mounted) {
                  _rebuild(() => _detailOpen = false);
                }
              },
            ),
          );
          return MacCommandScope(
            commands: {
              MacCommand.find: MacCommandHandler(
                !_detailOpen && search != null ? _focusSidebarSearch : null,
              ),
              // Show or hide the sidebar is the chat list's drawer on
              // Windows and Linux, while the list is showing; a wide window
              // keeps its sidebar.
              if (bindsDesktopChords(Theme.of(context).platform))
                MacCommand.toggleSidebar: MacCommandHandler(
                  _detailOpen ? null : _toggleDrawer,
                ),
            },
            child: phone,
          );
        }
        if (platformChromeOf(context) != PlatformChrome.ios) return scaffold;
        return MacCommandScope(
          commands: {
            MacCommand.find: MacCommandHandler(
              isWide && search != null ? _focusSidebarSearch : null,
            ),
          },
          child: scaffold,
        );
      },
    );
  }

  /// Takes the prompt [messageId] of [thread] back, asking first when turns
  /// after it would be dropped. The confirmed plan goes with the request, so
  /// a chat that changed meanwhile is refused rather than cut further.
  Future<void> _editPromptAt(
    ChatThread thread,
    String messageId,
    PromptEditPlan plan,
  ) async {
    if (plan.dropsTurns && !await confirmPromptEdit(context, plan)) return;
    if (!mounted) return;
    await _chat.editPrompt(thread, messageId, confirmed: plan);
  }

  /// "Branches" for [thread]'s menus, or null when the family this rebuild
  /// built for it is null. Only the map value is used (null is no family), so
  /// a row without one costs no list scan.
  BranchFamilyOffer? _branchFamilyOffer(
    ChatThread? thread,
    BranchFamily? family,
  ) {
    if (thread == null || family == null) return null;
    return BranchFamilyOffer(
      onSelected: () {
        final fresh = _chat.branchFamilyOf(thread);
        if (fresh != null) unawaited(_showBranchFamily(fresh));
      },
    );
  }

  /// Lists the family and opens the chat the user picks. Every row is a loaded
  /// chat, so nothing is fetched and nothing is resent.
  Future<void> _showBranchFamily(BranchFamily family) async {
    (_maybeRead<Breadcrumbs>() ?? Breadcrumbs.none)('chat.branch_family.open', {
      'rows': family.rows.length > 3 ? '4+' : '${family.rows.length}',
    });
    final root = Navigator.of(context, rootNavigator: true).context;
    final picked = await showAdaptiveSheet<BranchFamilyRow>(
      root,
      builder: (sheet) => BranchFamilySheet(
        family: family,
        onOpen: (row) => Navigator.of(sheet).pop(row),
      ),
    );
    if (picked == null || !mounted) return;
    _chat.open(
      NotificationTarget(threadId: picked.id, profile: _chat.profile),
      fetchMissing: false,
    );
  }
}
