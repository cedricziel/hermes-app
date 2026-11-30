part of 'app_shell.dart';

extension _AppShellNavigation on _AppShellState {
  /// The destinations the sidebar offers on this server, in its order.
  List<_Destination> _offeredDestinations(BuildContext context) {
    final mac = platformChromeOf(context) == PlatformChrome.macos;
    return [
      _Destination.chat,
      if (_bots) _Destination.bots,
      if (_kanban) _Destination.kanban,
      if (_schedules) _Destination.schedules,
      if (mac && _chatProfiles != null) _Destination.profiles,
      if (mac && _serverCare != null && _careSupported) _Destination.server,
    ];
  }

  /// The palette's destination rows: the same list the sidebar shows, each
  /// selecting through the sidebar's own callback.
  List<PaletteResult> _paletteDestinations() {
    if (!mounted) return const [];
    final offered = _offeredDestinations(context);
    // With one destination the shell shows no sidebar, so the palette lists
    // none either.
    if (offered.length < 2) return const [];
    final serverLabel = context.l10n.serverCareTitle;
    return [
      for (final destination in offered)
        PaletteResult(
          kind: PaletteKind.destination,
          // The Server row's label is filled in where it is listed.
          label: destination == _Destination.server
              ? serverLabel
              : _AppShellState._labels[destination]!.label,
          onRun: () => _selectByUser(destination),
        ),
    ];
  }

  /// Opens the command palette over the shell, or closes the one already open
  /// when the menu item or the chord runs again.
  void _togglePalette() {
    final open = _palette;
    if (open != null) {
      open.close();
      return;
    }
    if (!mounted) return;
    if (_maybeRead<AppLockController>()?.covered ?? false) return;
    // A dialog, sheet or menu blocks it; a page pushed over the chat does not
    // (the palette still acts in the main window). The observer is not
    // provided here, so this uses the focus heuristic of `isModalBlocking`:
    // every popup route in the app takes focus.
    if (isModalBlocking(null)) return;
    final registry = MacCommandScope.registryOf(context);
    if (registry == null) return;
    final l10n = context.l10n;
    final handle = showCommandPalette(
      context,
      commands: paletteCommandResults(
        registry: registry,
        l10n: l10n,
        platform: menuPlatformOf(Theme.of(context).platform),
        notAvailable: l10n.commandPaletteNotAvailable,
      ),
      sources: _paletteSources,
    );
    _palette = handle;
    unawaited(
      handle.closed.whenComplete(() {
        if (identical(_palette, handle)) _palette = null;
      }),
    );
  }

  /// Puts Chat in front. The chat asks for this when a notification tap or
  /// shared content lands there while another page is on screen. Screens
  /// pushed over that page (a task, board management, a job) are dismissed
  /// too, or the user would stay on them; so are pages pushed over Chat
  /// itself (Skills, Plugins), which would hide the new content.
  void _showChat() {
    DesktopNavigationHistoryScope.maybeOf(context)?.clear();
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (_current == _Destination.chat) return;
    _select(_Destination.chat, cancelHandoff: false);
  }

  /// Forgets a destination that went off, so it is not rebuilt, or reloaded,
  /// by coming back on.
  void _drop(_Destination destination) {
    _opened.remove(destination);
    if (_current == destination) {
      _current = _Destination.chat;
      _breadcrumbs('nav.destination', {'destination': 'chat', 'gone': true});
    }
    if (destination == _Destination.schedules) {
      final controller = _schedulesController;
      _schedulesController = null;
      // The page still listens until this frame is built.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => controller?.dispose(),
      );
    }
  }

  void _selectByUser(_Destination destination) {
    _shareEntryValid = destination == _Destination.chat;
    if (destination == _Destination.chat) {
      _rebuild(() => _shareEntry++);
    }
    _select(destination);
  }

  void _recoverShared(VoidCallback action, int entry) {
    if (!mounted || !_shareEntryValid || entry != _shareEntry) return;
    _queueExternalNavigation(action);
  }

  void _select(_Destination destination, {bool cancelHandoff = true}) {
    if (cancelHandoff) _maybeRead<HandoffController>()?.cancel();
    _sidebar.closeOverlay();
    if (_current == destination) return;
    DesktopNavigationHistoryScope.maybeOf(context)?.clear();
    _breadcrumbs('nav.destination', {'destination': destination.name});
    _rebuild(() {
      _current = destination;
      _opened.add(destination);
      if (destination == _Destination.schedules) _ensureSchedules();
    });
    // The Profiles page and the switcher share one list, read once when the
    // shell was built; nothing tells it that a profile was made elsewhere.
    final profiles = _chatProfiles;
    if (destination == _Destination.profiles && profiles != null) {
      unawaited(profiles.load());
    }
    _syncSchedules();
  }

  RootNavigationQueue get _externalNavigation =>
      _navigationQueue ??= RootNavigationQueue(
        navigator: Navigator.of(context),
        root: ModalRoute.of(context)!,
        history: DesktopNavigationHistoryScope.maybeOf(context),
        canNavigate: () => _authorizedOwner && !(_appLock?.covered ?? false),
      );

  void _queueExternalNavigation(VoidCallback action, [bool isLaunch = false]) {
    if (!mounted || (isLaunch && !_externalNavigation.canAcceptLaunch)) return;
    _beginExternalNavigation();
    _externalNavigation.request((_) {
      if (mounted) action();
    }, isLaunch: isLaunch);
  }

  int _beginExternalNavigation() {
    _shareEntryValid = false;
    _waitingLink = null;
    _pendingJob = null;
    return ++_externalIntentRevision;
  }

  void _openJob(NotificationTarget target) =>
      _queueExternalNavigation(() => _openJobAtRoot(target));

  void _openJobAtRoot(NotificationTarget target) {
    if (!_schedulesKnown) {
      _pendingJob = target;
      return;
    }
    if (!_schedules) {
      _breadcrumbs('nav.notification.ignored', {
        'kind': 'job',
        'reason': 'unavailable',
      });
      return;
    }
    _select(_Destination.schedules);
    _schedulesController?.requestOpen(
      target.jobId ?? '',
      profile: target.profile,
    );
  }
}
