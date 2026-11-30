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
    switch (prompt.action) {
      case StarterAction.send:
        _send(prompt.text);
      case StarterAction.prefill:
        _rebuild(
          () => _composerController.value = TextEditingValue(
            text: prompt.text,
            selection: TextSelection.collapsed(offset: prompt.text.length),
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
        _showMessage('Remove attachments before running a slash command.');
        return false;
      }
      unawaited(_sendSlash(typed));
      return false;
    }
    if (!_recipientSendAllowed || !_chat.modelSendAllowed) return false;
    _rebuild(() => _queueSending = true);
    final target = _chat.selectedThread;
    final profile = _chat.profile;
    bool accepted;
    try {
      accepted = await _chat.submit(typed, files);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'a prompt send');
      _showMessage('Could not send this prompt. Your draft was kept.');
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
