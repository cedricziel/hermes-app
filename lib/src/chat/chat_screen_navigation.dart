part of 'chat_screen.dart';

/// Chat selection, commands, inspectors, and related destinations.
extension _ChatScreenNavigation on _ChatScreenState {
  void _showChats() {
    _composerFocus.unfocus();
    _rebuild(() => _detailOpen = false);
  }

  void _showDetail() {
    if (!mounted) return;
    _rebuild(() => _detailOpen = true);
    _scaffoldKey.currentState?.closeDrawer();
  }

  /// Puts the cursor in the composer of the new chat a window opens on, so
  /// typing can start at once. A phone opens on the chat list, and focus that
  /// something else took meanwhile stays where it is.
  void _focusComposerOnLaunch() {
    if (!mounted || !_showsWelcome || !(_wide || _mac || _detailOpen)) return;
    if (_maybeRead<AppLockController>()?.covered ?? false) return;
    final focused = FocusManager.instance.primaryFocus;
    if (focused != null && focused is! FocusScopeNode) return;
    _composerFocus.requestFocus();
  }

  /// Opens the toolbar search of a Mac window and puts the cursor in it. A
  /// compact window shows the sidebar too, where the results go.
  void _beginSearch() {
    final search = _chat.search;
    if (search == null) return;
    if (!search.active) {
      search.begin();
      final sidebar = MacSidebarScope.read(context);
      if (isMacCompact(context) && sidebar != null && !sidebar.overlayOpen) {
        sidebar.toggle(compact: true);
      }
    }
    if (_searchFocus.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _openHit(ThreadSearchHit hit, {bool remember = true}) {
    _showDetail();
    _chat.openSearchHit(hit, remember: remember);
    _closeDrawerIfNarrow();
  }

  /// Puts the cursor in the sidebar's search field, which an iPad shows beside
  /// the chat.
  void _focusSidebarSearch() => _searchFocus.requestFocus();

  /// Opens Find in Conversation over the open chat, or closes it. A second
  /// call closes it, as the menu item and the header action do.
  void _toggleFind() {
    if (_chat.selectedThread == null) return;
    if (!_findOpen) {
      _composerHadFocusBeforeFind = _composerFocus.hasFocus;
      _findOwner = (_chat.profile, _chat.selectedId);
    }
    _rebuild(() => _findOpen = !_findOpen);
    if (!_findOpen) _restoreComposerFocusAfterFind();
  }

  void _closeFind() {
    if (!_findOpen) return;
    _rebuild(() => _findOpen = false);
    _restoreComposerFocusAfterFind();
  }

  /// Gives the caret back to the composer when Find took it from there; a
  /// reader who was not typing keeps the transcript's focus.
  void _restoreComposerFocusAfterFind() {
    final had = _composerHadFocusBeforeFind;
    _composerHadFocusBeforeFind = false;
    if (had && _composerFocus.canRequestFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _findOpen == false) _composerFocus.requestFocus();
      });
    }
  }

  /// Opens the Activity panel: the inspector beside or over a wide chat, a
  /// sheet on a phone. A second call closes the inspector.
  void _toggleActivity({String source = 'button'}) {
    final crumbs = _maybeRead<Breadcrumbs>() ?? Breadcrumbs.none;
    if (_wide) {
      _rebuild(() => _activityOpen = !_activityOpen);
      if (!_activityOpen) _agentSelection.clear();
      crumbs(_activityOpen ? 'chat.activity.opened' : 'chat.activity.closed', {
        'surface': 'inspector',
        if (_activityOpen) 'source': source,
      });
      return;
    }
    final thread = _chat.selectedThread;
    if (thread == null) return;
    crumbs('chat.activity.opened', {'surface': 'sheet', 'source': source});
    final grower = _activitySheet = DraggableScrollableController();
    void grow([int tries = 0]) {
      // A detail needs the room: the sheet goes to its full height.
      if (_agentSelection.key == null) return;
      if (grower.isAttached) {
        unawaited(
          grower.animateTo(
            1,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      } else if (tries < 8 && mounted) {
        // The sheet is still being pushed.
        WidgetsBinding.instance.addPostFrameCallback((_) => grow(tries + 1));
      }
    }

    _agentSelection.addListener(grow);
    grow();
    final sheet = showKanbanDetentSheet(
      sheet: grower,
      context,
      (controller) => ListenableBuilder(
        // The profile may change while the sheet is open, and with it the
        // screen.
        listenable: _chat,
        builder: (_, _) => BoundActivityPanel(
          chat: _chat,
          thread: thread,
          screen: _screen,
          onEnlargeScreen: () => _openViewer('card'),
          scrollController: controller,
          selection: _agentSelection,
          onClose: () => Navigator.of(context).pop(),
          checkpointsAndContext: true,
        ),
      ),
    );
    unawaited(
      sheet.then((_) {
        crumbs('chat.activity.closed', {'surface': 'sheet'});
        if (mounted) {
          _agentSelection
            ..removeListener(grow)
            ..clear();
        }
        _activitySheet = null;
        grower.dispose();
      }),
    );
  }

  /// Shows an agent's details from the transcript's agent card: the Activity
  /// panel opens at that agent (it only opens, never closes).
  void _showAgentDetails(String agentId) {
    final thread = _chat.selectedThread;
    final roster = thread == null ? null : _chat.subagentsIn(thread);
    if (roster == null) return;
    // The sheet listens for a selection to grow, so it opens first.
    if (_wide ? !_activityOpen : _activitySheet == null) {
      _toggleActivity(source: 'transcript');
    }
    _agentSelection.select(agentKeyOf(roster, agentId), source: 'transcript');
  }

  /// What the menu bar's File and Chat menus do here.
  Map<MacCommand, MacCommandHandler> _menuCommands({
    required bool ios,
    required bool files,
  }) {
    final thread = _chat.selectedThread;
    final housekeeping = _chat.housekeeping;
    final managed = thread != null && thread.remote && housekeeping != null;
    VoidCallback? on(ThreadAction action, {required bool when}) => when
        ? () => runThreadAction(
            context,
            action,
            thread: thread!,
            housekeeping: housekeeping,
          )
        : null;
    return {
      MacCommand.newChat: MacCommandHandler(_startThread),
      // Find in this chat's loaded messages; ⌘F keeps the cross-chat search.
      MacCommand.findInConversation: MacCommandHandler(
        thread == null ? null : _toggleFind,
      ),
      MacCommand.openInNewWindow: MacCommandHandler(
        _windows != null && thread != null && thread.remote
            ? () => unawaited(_openInWindow(thread))
            : null,
      ),
      // An iPad's Find is offered from the layout, where the sidebar is known.
      if (!ios)
        MacCommand.find: MacCommandHandler(
          _chat.search == null ? null : _beginSearch,
        ),
      // Disabled without a parent, while it is being read and once Hermes said
      // it is gone.
      MacCommand.openParentChat: MacCommandHandler(
        thread != null && _chat.canOpenBranchParent(thread, ignoringLock: true)
            ? () => unawaited(_chat.openBranchParent(thread))
            : null,
      ),
      MacCommand.pinThread: MacCommandHandler(
        on(ThreadAction.pin, when: managed),
        title: thread?.pinned ?? false
            ? context.l10n.macosMenuUnpin
            : context.l10n.macosMenuPin,
      ),
      MacCommand.renameThread: MacCommandHandler(
        on(ThreadAction.rename, when: managed && !thread.isCanonicalBotChat),
      ),
      // Disabled while the chat replies or the server cannot move it.
      MacCommand.changeFolder: MacCommandHandler(
        thread != null &&
                _chat.workspaceChangeOffered(thread) &&
                _chat.workspaceMoveBlock(thread) == null
            ? () => _changeFolder(thread)
            : null,
      ),
      MacCommand.copyTranscript: MacCommandHandler(
        on(
          ThreadAction.copyTranscript,
          when: thread != null && thread.messages.isNotEmpty,
        ),
      ),
      // Offered in the menu bar for every chat, disabled where the context
      // menus leave the row out (no chat, a local chat, no profile) and while
      // an export runs.
      MacCommand.exportThread: MacCommandHandler(switch (_exportJsonOffer(
        thread,
      )) {
        final offer? when offer.enabled => offer.onSelected,
        _ => null,
      }),
      MacCommand.archiveThread: MacCommandHandler(
        on(ThreadAction.archive, when: managed),
      ),
      if (!ios) MacCommand.compress: _ChatScreenCheckpoints(this)._compress(),
      MacCommand.toggleInspector: MacCommandHandler(
        thread == null ? null : () => _toggleActivity(source: 'menu'),
        title: _activityOpen
            ? context.l10n.chatActivityInspectorHide
            : context.l10n.chatActivityInspectorShow,
      ),
      MacCommand.deleteThread: MacCommandHandler(
        on(ThreadAction.delete, when: managed),
      ),
      // Disabled while the server has no Files, or no chat is open.
      MacCommand.showFiles: MacCommandHandler(
        files && thread != null ? () => _showFiles(FilesOpenedFrom.menu) : null,
      ),
    };
  }

  /// "Change Folder…" for [thread]'s menu: only for the open chat, while the
  /// server can move it; disabled while it replies.
  ChangeFolderOffer? _changeFolderOffer(ChatThread thread) {
    if (!workspacesOffered(_chat) ||
        thread.id != _chat.selectedId ||
        !thread.remote) {
      return null;
    }
    final block = _chat.workspaceMoveBlock(thread);
    if (!_chat.workspaceChangeOffered(thread)) return null;
    return ChangeFolderOffer(
      enabled: block == null,
      onSelected: () => _changeFolder(thread),
    );
  }

  /// Opens the folder details of [thread] with the picker over them.
  void _changeFolder(ChatThread thread) {
    _closeDrawerIfNarrow();
    unawaited(
      showWorkingDirectoryDetails(
        context,
        chat: _chat,
        thread: thread,
        openPicker: true,
      ),
    );
  }

  /// Opens the drawer of the chat list, or closes it while it is open.
  void _toggleDrawer() {
    final scaffold = _chatsScaffoldKey.currentState;
    if (scaffold == null) return;
    if (scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
    } else {
      scaffold.openDrawer();
    }
  }

  /// Opens the Files page of the chat in front.
  void _showFiles(FilesOpenedFrom from) {
    _closeDrawerIfNarrow();
    unawaited(openFiles(context, _chat, from: from));
  }

  void _copyTranscript(ChatThread thread) => runThreadAction(
    context,
    ThreadAction.copyTranscript,
    thread: thread,
    housekeeping: thread.remote ? _chat.housekeeping : null,
  );

  /// "profile · model" under the chat's title, leaving out what is unknown.
  String? _toolbarModelId() =>
      (_chat.modelChoice ?? _chat.modelOptions?.current)?.modelId;

  void _selectThread(String id) {
    _showDetail();
    if (_leaveToWindow(id, () => _selectThread(id))) return;
    _handoff?.cancel();
    _chat.select(id);
    _closeDrawerIfNarrow();
  }

  Future<void> _openProfiles() async {
    final owner = _avatarAuth?.ownerGeneration;
    _closeDrawerIfNarrow();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfilesScreen(
          repository: _profiles,
          models: _chat.models,
          chatProfile: _chat.profile,
          onSwitched: _chat.repository == null ? null : _chat.loadThreads,
        ),
      ),
    );
    if (!mounted || owner != _avatarAuth?.ownerGeneration) return;
    if (_profiles != null) await _loadRecipients();
    if (!mounted || owner != _avatarAuth?.ownerGeneration) return;
    await _chat.refreshModelOptions();
  }

  /// The composer's "Set up a model": Model providers where the server has it
  /// (on the lost provider when the default's provider lost its key), the
  /// terminal command otherwise.
  Future<void> _setupModel() async {
    if (_providersOffered) {
      _openProviders(ProvidersEntry.composer, focus: _setupFocus());
      return;
    }
    final profile = _chat.profile;
    final owner = _avatarAuth?.ownerGeneration;
    await showModelSetup(context, profile);
    if (!mounted ||
        owner != _avatarAuth?.ownerGeneration ||
        profile != _chat.profile) {
      return;
    }
    await _chat.refreshModelOptions();
  }

  void _openMessaging() {
    _closeDrawerIfNarrow();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MessagingScreen(
          repository: _messaging?.forProfile(_chat.profile),
          changeSource: _chat.transport is GatewayConnectionTransport
              ? _chat.transport as GatewayConnectionTransport
              : null,
        ),
      ),
    );
  }

  /// Skills asks for a message to be drafted when the user wants the agent to
  /// delete a skill; it is put in the composer for the user to send.
  Future<void> _openSkills() async {
    _closeDrawerIfNarrow();
    final draft = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => SkillsScreen(
          repository: _skills,
          chatProfile: _chat.profile,
          changeSource: _chat.transport is GatewayConnectionTransport
              ? _chat.transport as GatewayConnectionTransport
              : null,
        ),
      ),
    );
    if (draft == null || !mounted) return;
    widget.onShowChat?.call();
    _rebuild(() => _appendToComposer(draft));
  }

  Future<void> _openMemory() async {
    _closeDrawerIfNarrow();
    await openMemory(
      context,
      from: MemoryEntryPoint.sidebar,
      profile: _chat.profile,
      transport: _chat.transport,
    );
    if (mounted) unawaited(_refreshMemoryWaiting(supersede: true));
  }

  /// Personality (SOUL.md) of the chat's profile. The page is bound to that
  /// name; a chat that names none works in the server's launch profile, as
  /// every other profile-bound page does, and nothing opens while that is not
  /// known.
  Future<void> _openSoul() async {
    _closeDrawerIfNarrow();
    final resolver = _chat.profileResolver;
    var profile = resolver?.resolve(_chat.profile);
    if (profile == null && resolver != null) {
      // Not read yet, or the read failed earlier: ask once more.
      try {
        await resolver.load();
      } on Object catch (error, stack) {
        reportChatBug(error, stack, 'a soul profile load');
        // Left unresolved: nothing is opened.
      }
      if (!mounted) return;
      profile = resolver.resolve(_chat.profile);
    }
    if (profile == null) return;
    await openSoul(context, profile: profile, from: SoulOpenedFrom.sidebar);
  }

  void _openPlugins() {
    _closeDrawerIfNarrow();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PluginsScreen(repository: _plugins!.forProfile(_chat.profile)),
      ),
    );
  }

  void _openMcp() {
    _closeDrawerIfNarrow();
    Navigator.of(context).push(
      MaterialPageRoute(
        // The chat's profile, else the launch profile (the screen reads it
        // when this is null).
        builder: (_) => McpServersScreen(
          repository: _mcp!,
          profiles: _profiles,
          profile: _chat.profileResolver?.resolve(_chat.profile),
        ),
      ),
    );
  }

  /// Whether the Tools entry shows: the server has answered a list.
  bool get _toolsOffered =>
      _tools != null && (_toolsAvailability?.offered ?? false);

  Future<void> _openTools() async {
    _closeDrawerIfNarrow();
    final availability = _toolsAvailability;
    // The chat's profile, else the launch profile. Not the one the list was
    // last asked for: that may be another chat's.
    final resolver = _chat.profileResolver;
    var profile = resolver?.resolve(_chat.profile);
    if (profile == null && resolver != null) {
      // Not read yet, or the read failed earlier: ask once more.
      try {
        await resolver.load();
      } on Object catch (error, stack) {
        reportChatBug(error, stack, 'a tools profile load');
        // Left unresolved: nothing is opened.
      }
      if (!mounted) return;
      profile = resolver.resolve(_chat.profile);
    }
    final tools = profile == null ? null : _tools?.forProfile(profile);
    if (tools == null) return;
    // The Computer use details link to the bot's screen. The status is read
    // (no frames) while the Tools screen is open, so the link follows whether
    // the profile has one; a chat with no Bot Screen controller offers none.
    final screen = _screen;
    final screenProfile = _screenProfile;
    final watch = screen?.watch(frames: false);
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ToolsScreen(
            repository: tools,
            availability: availability,
            // A deleted profile: read the list of profiles again.
            onProfileGone: _profiles == null
                ? null
                : () => unawaited(_loadRecipients()),
            botScreen: screen == null
                ? null
                : ToolsBotScreenLink(
                    changes: screen,
                    // The chat may have moved to another profile since: the
                    // viewer always opens the current one, so the link is
                    // only for the profile it was made for.
                    offered: () =>
                        identical(_screen, screen) &&
                        _screenProfile == screenProfile &&
                        screen.status != null &&
                        !screen.unsupported,
                    open: () {
                      if (identical(_screen, screen) &&
                          _screenProfile == screenProfile) {
                        _openViewer('tools');
                      }
                    },
                  ),
          ),
        ),
      );
    } finally {
      watch?.release();
    }
    // Switches made there change what the entry and the count know.
    if (mounted) unawaited(availability?.refresh(tools.profile));
  }

  /// Whether the Model providers entries show: the server answers the
  /// model options the screen reads (a 404 there means an older Hermes).
  bool get _providersOffered =>
      _providers != null &&
      _chat.modelOptionsState != ModelOptionsState.unsupported;

  /// Where Model providers starts for a profile that cannot chat: on the
  /// provider that lost its key, else at "Add a provider".
  ProvidersFocus _setupFocus() =>
      ProvidersFocus.providerOrAdd(_chat.modelOptions?.missing?.providerId);

  /// The welcome card for a profile with no usable model, or null while the
  /// starter prompts show.
  Widget? _welcomeCard() {
    final data = _providers == null
        ? null
        : connectCardFor(
            _chat.modelOptionsState,
            _chat.modelOptions,
            profile: _chat.profile ?? 'default',
            settled: _chat.settledModelOptionsState,
            warmingUnchanged: _chat.warmingUnchanged,
          );
    if (data == null) return null;
    return ConnectModelCard(
      data: data,
      onPressed: data.kind == ConnectCardKind.loading
          ? () => unawaited(_chat.checkModelOptionsAgain())
          : () => _openProviders(
              ProvidersEntry.welcome,
              focus: ProvidersFocus.providerOrAdd(data.providerId),
            ),
    );
  }

  /// A failed reply's "Check model providers": the provider of the model the
  /// chat picked, else the default model's.
  void _checkProviders() => _openProviders(
    ProvidersEntry.reply,
    focus: ProvidersFocus.providerOrAdd(
      _chat.modelChoice?.providerId ?? _chat.modelOptions?.current?.providerId,
    ),
  );

  void _openProviders(ProvidersEntry source, {ProvidersFocus? focus}) {
    final providers = _providers;
    if (providers == null) return;
    _closeDrawerIfNarrow();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => ProvidersScreen(
              repository: providers,
              profile: _chat.profile,
              entry: source,
              focus: focus,
              // The pill and the welcome view follow what the screen did.
              onChanged: () => unawaited(_chat.refreshModelOptions()),
            ),
          ),
        )
        .then((_) {
          if (mounted) unawaited(_chat.refreshModelOptions());
        });
  }

  void _openHelperModels() {
    _closeDrawerIfNarrow();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            HelperModelsScreen(repository: _models!, profile: _chat.profile),
      ),
    );
  }

  void _showConnection() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  void _closeDrawerIfNarrow() {
    MacSidebarScope.read(context)?.closeOverlay();
    if (!isWideLayout(context)) {
      _scaffoldKey.currentState?.closeDrawer();
      _chatsScaffoldKey.currentState?.closeDrawer();
    }
  }
}
