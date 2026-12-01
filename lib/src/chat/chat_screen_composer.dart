part of 'chat_screen.dart';

/// Slash command discovery, starter prompts, and prompt submission.
extension _ChatScreenComposer on _ChatScreenState {
  void _onComposerText() {
    _ChatScreenCheckpoints(this)._forgetHandBack();
    if (!_composerController.text.startsWith('/')) {
      _slashContext = null;
      _slashFetchGeneration++;
      return;
    }
    final contextKey = '${_chat.profile}\u0000${_chat.selectedId}';
    if (_slashContext == contextKey) return;
    _slashContext = contextKey;
    final generation = ++_slashFetchGeneration;
    _rebuild(() => _slashCommands = const []);
    _chat
        .slashCommands()
        .then((commands) {
          if (mounted &&
              _slashContext == contextKey &&
              _slashFetchGeneration == generation) {
            _rebuild(() => _slashCommands = commands);
          }
        })
        .catchError((Object error, StackTrace stack) {
          reportBug(error, stack, 'the slash command list');
          if (mounted &&
              _slashContext == contextKey &&
              _slashFetchGeneration == generation) {
            _rebuild(() => _slashCommands = const []);
          }
        });
  }

  bool get _showsWelcome => _chat.selectedThread?.messages.isEmpty ?? true;

  /// Reads the starter context again for another profile, or once it is
  /// older than the loader's max age. Called while the welcome view is shown,
  /// on a controller change or when the app comes back.
  void _refreshStarter() {
    final loader = _starterLoader;
    if (loader == null) return;
    final profile = _chat.profile;
    final last = _starterRequest;
    final sameProfile = last != null && last.profile == profile;
    if (sameProfile && DateTime.now().difference(last.at) < loader.maxAge) {
      return;
    }
    if (!sameProfile) _starter = null;
    _starterRequest = (profile: profile, at: DateTime.now());
    loader.load(profile).then((context) {
      if (!mounted || _chat.profile != profile) return;
      _rebuild(() => _starter = context);
    });
  }

  /// Binds the prompt library to the signed-in server and account, and drops
  /// it, with its stored prompts, on an explicit sign-out or a change of
  /// either. A test may inject its own store instead.
  void _initPromptLibrary(AuthController? auth, AppEventLogger? events) {
    final injected = widget.promptLibrary;
    if (injected != null) {
      _promptLibrary = injected;
      return;
    }
    _promptLibraryAuth = auth;
    _promptLibraryEvents = events ?? noopAppEventLogger;
    // The same method tear-off must be added and removed: an extension
    // tear-off is not equal to a second one, so the listener would outlive
    // the screen and touch a disposed store.
    auth?.addListener(_onPromptLibraryScope);
    _promptLibrarySignedOut = auth?.signedOut.listen((_) {
      if (auth.sessionExpired) return;
      unawaited(_deletePromptLibrary());
    });
    _applyPromptLibraryScope(rebuild: false);
  }

  /// Creates the store for the current connection, or drops the one of
  /// another server or account (deleting what it stored), so a different
  /// person signing in on this device reads an empty library.
  ///
  /// A session expiry only closes protected requests; it leaves the same
  /// person's scope, and its prompts, in place. `_deletePromptLibrary` is the
  /// explicit departure.
  void _applyPromptLibraryScope({bool rebuild = true}) {
    final auth = _promptLibraryAuth;
    if (auth?.sessionExpired == true && _promptLibraryScope != null) return;
    final next = promptLibraryScopeFor(
      serverUrl: auth?.baseUrl,
      accountKey: auth == null ? null : windowSessionOwnerKey(auth),
    );
    if (next == _promptLibraryScope) return;
    final previous = _promptLibraryScope;
    final previousStore = _promptLibrary;
    final owned = _ownsPromptLibrary;
    _promptLibraryScope = next;
    _promptLibrary = null;
    _ownsPromptLibrary = false;
    if (previous != null && previous != next) {
      _retirePromptLibrary(previousStore, previous, owned: owned);
    }
    if (next != null) {
      _promptLibrary = PromptLibraryStore(
        scope: next,
        events: _promptLibraryEvents,
      );
      _ownsPromptLibrary = true;
    }
    if (rebuild && mounted) _rebuild(() {});
  }

  /// Deletes [scope]'s prompts after any write it still has in flight; the
  /// store of a screen that still owns it is dropped once the clear settled.
  void _retirePromptLibrary(
    PromptLibraryStore? store,
    PromptLibraryScope scope, {
    required bool owned,
  }) {
    if (!owned || store == null) {
      unawaited(PromptLibraryStore.deleteStored(scope));
      return;
    }
    unawaited(store.clearStored().whenComplete(store.dispose));
  }

  Future<void> _deletePromptLibrary() async {
    final scope = _promptLibraryScope;
    final store = _promptLibrary;
    final owned = _ownsPromptLibrary;
    _promptLibraryScope = null;
    _promptLibrary = null;
    _ownsPromptLibrary = false;
    if (owned && store != null) {
      await store.clearStored();
      store.dispose();
    } else if (scope != null) {
      await PromptLibraryStore.deleteStored(scope);
    }
    if (mounted) _rebuild(() {});
  }

  /// Opens the prompt library over the chat and puts an inserted prompt into
  /// the draft, at the cursor, without sending anything.
  Future<void> _openPromptLibrary() async {
    final store = _promptLibrary;
    if (store == null) return;
    await showPromptLibrary(
      context,
      store: store,
      draft: _composerController.text,
      lock: _maybeRead<AppLockController>(),
      breadcrumbs: _maybeRead<Breadcrumbs>() ?? Breadcrumbs.none,
      onInsert: (body) {
        if (!mounted) return;
        _composerController.value = insertPrompt(
          _composerController.value,
          body,
        );
        _composerFocus.requestFocus();
      },
    );
  }

  List<StarterPrompt> _starterPrompts() {
    final context = _starter;
    if (context == null) return kGenericStarterPrompts;
    ChatThread? thread;
    for (final t in _chat.threads) {
      if (!t.remote || t.id == _chat.selectedId || t.title == kUntitledChat) {
        continue;
      }
      if (thread == null || t.updatedAt.isAfter(thread.updatedAt)) thread = t;
    }
    return buildStarterPrompts(
      StarterContext(
        failedJob: context.failedJob,
        kanbanTask: context.kanbanTask,
        recentChat: thread == null
            ? null
            : StarterChat(id: thread.id, title: thread.title),
        skill: context.skill,
      ),
    );
  }

  void _pickStarter(StarterPrompt prompt) {
    final text = prompt.text(context.l10n);
    switch (prompt.action) {
      case StarterAction.send:
        _send(text);
      case StarterAction.prefill:
        _rebuild(
          () => _composerController.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );
      case StarterAction.openThread:
        _selectThread(prompt.threadId!);
    }
  }

  /// The package composer reports attachments-only sends as an empty [text].
  ///
  /// Returns true once the chat accepted the prompt. Every refusal (a send
  /// already running, dictation, a slash command, a disabled composer, a
  /// failed submit) is false, so a caller that shows a receipt can wait for
  /// the answer. [includeAttachments] is false for a structured result's
  /// choice: it never takes the composer's draft attachments with it.
  /// [redirectToWindow] is false for a part too: the reader tapped here, so the
  /// prompt goes out here instead of focusing a window that shows the chat.
  /// [clearDraft] is false for a part: the composer holds a draft the part did
  /// not send, even when its text equals the option's label.
  Future<bool> _send(
    String text, {
    bool includeAttachments = true,
    bool redirectToWindow = true,
    bool clearDraft = true,
  }) async {
    if (_queueSending || _voiceRecording?.busy == true) return false;
    if (_slashSending) return false;
    if (redirectToWindow &&
        _leaveToWindow(
          _chat.selectedThread?.id,
          () => unawaited(
            _send(
              text,
              includeAttachments: includeAttachments,
              redirectToWindow: false,
            ),
          ),
        )) {
      return false;
    }
    final typed = text.trim();
    final files = includeAttachments
        ? List.of(_attachments)
        : const <SharedFile>[];
    if (typed.isEmpty && files.isEmpty) return false;
    if (typed.startsWith('/')) {
      if (files.isNotEmpty) {
        _showMessage(context.l10n.chatComposerRemoveAttachmentsForCommand);
        return false;
      }
      unawaited(_sendSlash(typed));
      return false;
    }
    if (!_recipientSendAllowed || !_chat.modelSendAllowed) return false;
    _rebuild(() => _queueSending = true);
    final target = _chat.selectedThread;
    final profile = _chat.profile;
    final sendFailed = context.l10n.chatComposerSendFailedDraftKept;
    bool accepted;
    try {
      accepted = await _chat.submit(typed, files);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'a prompt send');
      _showMessage(sendFailed);
      return false;
    } finally {
      if (mounted) _rebuild(() => _queueSending = false);
    }
    if (!mounted || !accepted) return false;
    // The prompt is accepted; clearing the composer is a separate courtesy for
    // a send that came from the field, not part of what "sent" means.
    if (clearDraft &&
        profile == _chat.profile &&
        (target == null || target == _chat.selectedThread) &&
        _composerController.text.trim() == typed &&
        _attachments.length == files.length &&
        files.every(_attachments.contains)) {
      _rebuild(() {
        _composerController.clear();
        _attachments.clear();
      });
    }
    return true;
  }

  /// Sends an option of a structured result through the same path as the
  /// composer, without the draft attachments, and reports whether the chat
  /// accepted it. A label that is a slash command is refused, since a tool
  /// must not run a chat command.
  Future<bool> _sendPartChoice(String label) async {
    if (label.trim().startsWith('/')) return false;
    return _send(
      label,
      includeAttachments: false,
      redirectToWindow: false,
      clearDraft: false,
    );
  }

  /// Whether a structured result may offer its choices: the composer's own
  /// send path is available. App Lock keeps it off even while covered.
  bool get _partsSendable =>
      _appLock?.covered != true &&
      !_queueSending &&
      _voiceRecording?.busy != true &&
      !_slashSending &&
      _recipientSendAllowed &&
      _chat.modelSendAllowed;

  Future<void> _sendSlash(String command) async {
    if (_slashSending) return;
    _rebuild(() => _slashSending = true);
    try {
      if (!await _chat.runSlashCommand(command) || !mounted) return;
      if (_composerController.text.trim() == command) {
        _composerController.clear();
      }
    } finally {
      _slashSending = false;
      if (mounted) _rebuild(() {});
    }
  }
}
