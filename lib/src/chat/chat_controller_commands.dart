part of 'chat_controller.dart';

/// One branch the user asked for, named to the server by [key]: of the chat
/// [threadId] of [profile], cut back by [dropTurns] prompts, while the chat
/// ended with the message [lastMessageId]. A chat that has moved on is a
/// different branch.
final class _BranchAttempt {
  _BranchAttempt(this.key, this.profile, ChatThread thread, this.dropTurns)
    : threadId = thread.id,
      lastMessageId = thread.messages.lastOrNull?.id;

  final String key;
  final String? profile;
  final String threadId;
  final int dropTurns;
  final String? lastMessageId;

  bool isFor(String? profile, ChatThread thread, int dropTurns) =>
      profile == this.profile &&
      thread.id == threadId &&
      dropTurns == this.dropTurns &&
      thread.messages.lastOrNull?.id == lastMessageId;
}

/// Slash commands and retry/edit actions for the last prompt.
extension _ChatControllerCommands on ChatController {
  Future<List<SlashCommand>> _slashCommandsImpl() async {
    if (!active) return const [];
    final epoch = _activityEpoch;
    try {
      final commands = await transport?.slashCommands(
        threadId: selectedThread?.remote == true ? selectedThread!.id : null,
        profile: _profile,
      );
      return _currentActivity(epoch) ? commands ?? const [] : const [];
    } on Object {
      if (!_currentActivity(epoch)) return const [];
      rethrow;
    }
  }

  /// Runs a gateway command without putting it through prompt.submit or the
  /// reply queue. Display-only command output stays in this visit's chat.
  Future<bool> _runSlashCommandImpl(String command) async {
    if (_ChatControllerCheckpoints(this)._actionHolds(selectedThread)) {
      // The composer's status line already says the files are restoring.
      return false;
    }
    if (_sessionStates[selectedThread]?.reclaimedReason != null) {
      report('Reopen this session before running another command.');
      return false;
    }
    final epoch = _activityEpoch;
    if (!_currentActivity(epoch)) return false;
    final bot = selectedThread?.botContext;
    if (bot != null &&
        RegExp(r'^/(?:title|rename)(?:\s|$)').hasMatch(command.trim())) {
      report(
        'Bot Chat keeps its canonical title. Edit the bot name in the roster.',
      );
      return false;
    }
    final compacting =
        bot != null && {'/new', '/reset'}.contains(command.trim());
    if (compacting) command = '/compress';
    if (command == '/new') {
      newThread();
      return true;
    }
    final transport = this.transport;
    if (transport == null) return false;
    final selected = selectedThread;
    if (selected != null && !selected.remote && selected.isReplying) {
      report('Wait for this chat to open before running a command.');
      return false;
    }
    final wasRemote = selected?.remote == true;
    final profile = _profile;
    try {
      final result = await transport.runSlashCommand(
        threadId: wasRemote ? selected!.id : null,
        profile: profile,
        command: command,
      );
      if (!_currentActivity(epoch)) return false;
      if (_profile != profile) return true;
      final thread =
          selected ??
          ChatThread(
            id: result.threadId,
            title: command,
            updatedAt: DateTime.now(),
            remote: true,
            modelChoice: _newChatModel,
          );
      if (selected == null) {
        // The command made the session without the pick for the next chat.
        _workspace.pending = null;
        _threads.insert(0, thread);
        _selectedId ??= thread.id;
      } else if (!selected.remote) {
        _bindThread(selected, result.threadId);
      }
      _bound.add(thread);
      if (compacting && botChats != null) {
        final BotModeChat canonical;
        try {
          canonical = await botChats!.open(bot.bot);
        } on Object catch (error, stack) {
          reportChatBug(error, stack, 'a bot chat reopen');
          if (_currentActivity(epoch)) {
            report('Bot Chat was compacted. Reopen the bot to continue.');
          }
          return true;
        }
        if (!_currentActivity(epoch) || _profile != profile) return true;
        if (canonical.storedId != thread.id) {
          _retargetBoundThread(thread, canonical.storedId);
        }
        thread.botContext = bot.withStoredId(canonical.storedId);
        await _refreshAfterSlash(thread, profile);
      }
      if (result.prefill != null && wasRemote) {
        await _refreshAfterSlash(thread, profile);
      }
      if (!_currentActivity(epoch)) return false;
      void append(ChatRole role, String content) {
        if (content.isEmpty) return;
        final message = ChatMessage(
          id: _newMessageId(thread),
          role: role,
          content: content,
          createdAt: DateTime.now(),
        );
        thread.messages.add(message);
        for (final flyer in chatMessageToFlyer(message)) {
          controllerFor(thread).insertMessage(flyer);
        }
      }

      append(ChatRole.user, command);
      append(ChatRole.assistant, result.output);
      thread.updatedAt = DateTime.now();
      notifyListeners();
      if (!_currentActivity(epoch)) return false;
      if (result.prefill case final draft?) onPrefill?.call(draft);
      if (!_currentActivity(epoch)) return false;
      if (result.prompt case final prompt? when prompt.isNotEmpty) {
        await _submitTo(
          thread,
          prompt,
          const [],
          displayText: result.display ?? command,
        );
      }
      return true;
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'a slash command');
      if (_currentActivity(epoch)) report('Could not run $command: $error');
      return false;
    }
  }

  Future<void> _refreshAfterSlash(ChatThread thread, String? profile) async {
    final epoch = _activityEpoch;
    final repository = this.repository;
    if (repository == null) return;
    if (!_currentActivity(epoch)) return;
    await _loadingMessages[thread.id];
    if (!_currentActivity(epoch)) return;
    try {
      final page = await repository.loadMessagePage(
        thread.id,
        profile: profile,
      );
      if (!_currentActivity(epoch) ||
          _profile != profile ||
          !_threads.contains(thread)) {
        return;
      }
      final kept = _heldAfterRefresh(thread, page);
      thread.messages
        ..clear()
        ..addAll(_mergedWithPage(kept, thread.id, page.messages));
      _reactionHistory(thread);
      _unloaded.remove(thread.id);
      _firstPageLanded(thread.id);
      if (page.hasMore) {
        _olderRows[thread.id] = page.rows;
      } else {
        _olderRows.remove(thread.id);
      }
      await controllerFor(thread)
          .setMessages(_ChatControllerCheckpoints(this)._flyerOf(thread));
      if (!_currentActivity(epoch)) return;
      notifyListeners();
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'the refresh after a slash command');
      if (_currentActivity(epoch)) {
        report('Command ran, but this chat could not be refreshed.');
      }
    }
  }

  /// What [thread] holds that a command's re-read must not drop: rows only
  /// this app has (command lines) and turns sent here, which may still be
  /// streaming. Rows read from Hermes are left to [page], the truth after
  /// the command, which may have undone some. A settled turn is dropped when
  /// the page does not hold its stored row (undone, or older than the page,
  /// which loading older messages brings back in place), or, without a receipt, when the page
  /// holds a prompt with the same words.
  List<ChatMessage> _heldAfterRefresh(ChatThread thread, MessagePage page) {
    final stored = {for (final m in page.messages) m.id};
    final storedPrompts = {
      for (final m in page.messages)
        if (m.role == ChatRole.user) m.content,
    };
    final kept = <ChatMessage>[];
    for (final turn in _turns([
      for (final m in thread.messages)
        if (m.id.contains('-local-')) m,
    ], stored: false)) {
      final first = turn.first;
      final settled = !turn.any((m) => m.isPending);
      final row = first.canonicalRow?.rowId;
      final gone = !settled
          ? false
          : row != null
          ? !stored.contains('${thread.id}-$row')
          : first.role == ChatRole.user &&
                !turn.any((m) => m.status == MessageStatus.error) &&
                storedPrompts.contains(first.content);
      if (!gone) kept.addAll(turn);
    }
    return kept;
  }

  /// Whether [m] is a prompt Hermes counts as a turn to undo: an ordinary
  /// user prompt, not a failed prompt or a slash command run only in this
  /// visit (which Hermes never stored as a turn).
  bool _isUndoablePrompt(ChatMessage m) =>
      m.isPrompt &&
      m.status != MessageStatus.error &&
      // A command run in this visit shows its text but was never a prompt; a
      // stored row is one whatever it starts with.
      (!m.id.contains('-local-') ||
          m.submittedText != null ||
          !m.content.startsWith('/'));

  /// The last prompt of [thread] Hermes counts as a turn.
  ChatMessage? _lastUndoablePrompt(ChatThread thread) =>
      thread.messages.reversed.where(_isUndoablePrompt).firstOrNull;

  /// The last prompt of [thread], with or without text. A note Hermes wrote
  /// as a user row, such as the one that resumes an interrupted turn, is not
  /// one: Hermes does not undo it as a turn, and sending it again would run
  /// that turn again.
  ChatMessage? _lastPrompt(ChatThread thread) =>
      thread.messages.reversed.where((m) => m.isPrompt).firstOrNull;

  /// The text of the last prompt of [thread], or null when it had none (it
  /// was only files) or there is no prompt.
  String? _lastPromptTextImpl(ChatThread thread) {
    final message = _lastPrompt(thread);
    if (message == null) return null;
    final text = message.submittedText ?? message.content;
    return text.isEmpty ? null : text;
  }

  /// Whether the last prompt of [thread] can be taken back on the server:
  /// edited, or sent again in place of its turn.
  bool _canEditLastPromptImpl(ChatThread thread, {bool ignoringHold = false}) {
    if (!active || _sessionStates[thread]?.reclaimedReason != null) {
      return false;
    }
    if (!ignoringHold && _turnHeldImpl(thread)) return false;
    final prompt = lastPromptText(thread);
    return transport != null &&
        _bound.contains(thread) &&
        !_undoing.containsKey(thread) &&
        !_ChatControllerCheckpoints(this)._actionHolds(thread) &&
        !_moveHolds(thread) &&
        !thread.isReplying &&
        !_queues.containsKey(thread) &&
        prompt != null &&
        !prompt.startsWith('/');
  }

  /// Whether the server may still be running the turn of the last reply of
  /// [thread] (see [ChatMessage.serverMayRun]): Retry, Edit and Branch wait,
  /// since the server would answer them busy, or run the prompt twice. A reply
  /// that is still replying holds them already.
  bool _turnHeldImpl(ChatThread thread) => _lastReplyHeld(thread) != null;

  /// The last reply of [thread] when it ended with the server possibly still
  /// running its turn.
  ChatMessage? _lastReplyHeld(ChatThread thread) {
    for (final message in thread.messages.reversed) {
      if (message.role != ChatRole.assistant) continue;
      return message.status == MessageStatus.error && message.serverMayRun
          ? message
          : null;
    }
    return null;
  }

  /// Sends the text of the last prompt again. The server drops the turn it
  /// replaces first, so the model does not see that reply again. A command, a
  /// prompt that had files (they are not sent again) and a server that cannot
  /// undo get a new turn instead.
  Future<void> _retryImpl(ChatThread thread) async {
    if (_sessionStates[thread]?.reclaimedReason != null) return;
    // The server may still run the turn: neither an undo nor a new prompt
    // goes out, and the actions say why.
    if (_turnHeldImpl(thread)) return;
    // A full restore is rewinding the chat: another undo would take a second
    // turn.
    if (_ChatControllerCheckpoints(this)._actionHolds(thread) ||
        _moveHolds(thread)) {
      return;
    }
    final epoch = _activityEpoch;
    final generation = _sessionActionGeneration(thread);
    if (!_currentActivity(epoch) ||
        !_sessionActionCurrent(thread, generation)) {
      return;
    }
    final prompt = lastPromptText(thread);
    if (prompt == null ||
        _undoing.containsKey(thread) ||
        _retrying.contains(thread)) {
      return;
    }
    if (prompt.startsWith('/')) {
      unawaited(runSlashCommand(prompt));
      return;
    }
    _retrying.add(thread);
    try {
      await _retryTurn(thread, prompt, epoch, generation);
    } finally {
      _retrying.remove(thread);
    }
  }

  Future<void> _retryTurn(
    ChatThread thread,
    String prompt,
    int epoch,
    int generation,
  ) async {
    if (canEditLastPrompt(thread) && _lastPrompt(thread)!.attachments.isEmpty) {
      final int? removed;
      try {
        removed = await _undoLastTurn(thread, TurnAction.retry);
      } on Object catch (error, stack) {
        reportChatBug(error, stack, 'a turn retry');
        if (_currentActivity(epoch) &&
            _sessionActionCurrent(thread, generation)) {
          _failTurnAction(thread, error, TurnAction.retry);
        }
        return;
      }
      if (!_currentActivity(epoch) ||
          !_sessionActionCurrent(thread, generation)) {
        return;
      }
      if (removed == 0) {
        // The server removed nothing: sending the prompt again would add a
        // second copy of the turn instead of replacing it.
        _failTurnAction(
          thread,
          StateError('the server removed no turn'),
          TurnAction.retry,
        );
        return;
      }
    }
    await _submitTo(thread, prompt, const []);
  }

  /// Takes the last prompt of [thread] back on the server and puts its text
  /// in the composer. Its files are not put back.
  Future<void> _editLastPromptImpl(ChatThread thread) async {
    if (_sessionStates[thread]?.reclaimedReason != null) return;
    final epoch = _activityEpoch;
    final generation = _sessionActionGeneration(thread);
    if (!_currentActivity(epoch) ||
        !_sessionActionCurrent(thread, generation) ||
        _sessionStates[thread]?.reclaimedReason != null) {
      return;
    }
    final prompt = lastPromptText(thread);
    if (prompt == null || !canEditLastPrompt(thread)) return;
    final int? removed;
    try {
      removed = await _undoLastTurn(thread, TurnAction.edit);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'a prompt edit');
      if (_currentActivity(epoch) &&
          _sessionActionCurrent(thread, generation)) {
        _failTurnAction(thread, error, TurnAction.edit);
      }
      return;
    }
    if (!_currentActivity(epoch) ||
        !_sessionActionCurrent(thread, generation) ||
        _sessionStates[thread]?.reclaimedReason != null) {
      return;
    }
    if (removed == null) {
      report("This Hermes server can't edit prompts. Update Hermes to edit.");
      return;
    }
    if (removed == 0) {
      _failTurnAction(
        thread,
        StateError('the server removed no turn'),
        TurnAction.edit,
      );
      return;
    }
    onPrefill?.call(prompt);
  }

  /// The prompt with the flyer id [messageId] of [thread], or null when no
  /// prompt answers to it.
  ChatMessage? _promptFor(ChatThread thread, String messageId) {
    for (final message in thread.messages) {
      if (!message.isPrompt) continue;
      if (message.id == messageId || messageId.startsWith('${message.id}-')) {
        return message;
      }
    }
    return null;
  }

  /// Whether the prompt [messageId] of [thread] can be taken back now.
  ///
  /// Stricter than the last prompt's edit: a turn of another client may run
  /// here, or the server may not have said whether one does, and undoing then
  /// could take back a turn this app never saw.
  bool _canEditPromptImpl(ChatThread thread, String messageId) {
    if (!active ||
        _sessionStates[thread]?.reclaimedReason != null ||
        !thread.remote) {
      return false;
    }
    if (_turnHeldImpl(thread) || _active.contains(thread.id) || !_activeKnown) {
      return false;
    }
    if (transport == null || !_bound.contains(thread)) return false;
    if (_undoing.containsKey(thread)) return false;
    if (_ChatControllerCheckpoints(this)._actionHolds(thread)) return false;
    if (_moveHolds(thread)) return false;
    if (thread.isReplying) return false;
    if (_queues.containsKey(thread)) return false;
    final prompt = _promptFor(thread, messageId);
    if (prompt == null) return false;
    final text = prompt.submittedText ?? prompt.content;
    return text.isNotEmpty && !text.startsWith('/');
  }

  PromptEditPlan? _promptEditPlanImpl(ChatThread thread, String messageId) {
    if (!_canEditPromptImpl(thread, messageId)) return null;
    final prompt = _promptFor(thread, messageId);
    final dropped = _promptsAfter(thread, messageId);
    if (prompt == null || dropped == null) return null;
    return PromptEditPlan(
      text: prompt.submittedText ?? prompt.content,
      droppedTurns: dropped,
    );
  }

  /// Takes back every turn after [messageId] on the server, one at a time,
  /// then that prompt's own turn, and hands its text back to the composer.
  /// Never undoes past the prompt.
  ///
  /// [confirmed] is the plan the user was asked about: when the chat changed
  /// since (a turn was added, the prompt moved), nothing is undone and the
  /// edit is reported as refused, so no uncounted turn is dropped.
  Future<void> _editPromptImpl(
    ChatThread thread,
    String messageId, {
    PromptEditPlan? confirmed,
  }) async {
    final plan = promptEditPlan(thread, messageId);
    if (plan == null) return;
    if (confirmed != null &&
        (confirmed.droppedTurns != plan.droppedTurns ||
            confirmed.text != plan.text)) {
      _failTurnAction(
        thread,
        StateError('the chat changed since the confirmation'),
        TurnAction.edit,
      );
      breadcrumbs('chat.prompt.edit', {
        'outcome': 'refused',
        'dropped': _promptEditBucket(plan.droppedTurns),
      });
      return;
    }
    final epoch = _activityEpoch;
    final generation = _sessionActionGeneration(thread);
    if (!_currentActivity(epoch) ||
        !_sessionActionCurrent(thread, generation)) {
      return;
    }
    final dropped = plan.droppedTurns;
    var remaining = dropped;
    // The later turns go first, then the chosen prompt's own turn, so sending
    // its text again replaces it rather than adding a second copy.
    while (true) {
      // A turn of another client that started mid-loop is not this edit's to
      // take back: stop before the next undo.
      if (_active.contains(thread.id) || !_activeKnown) {
        _failTurnAction(
          thread,
          const GatewayRpcException(4009, 'turn still running'),
          TurnAction.edit,
        );
        breadcrumbs('chat.prompt.edit', {
          'outcome': 'refused',
          'dropped': _promptEditBucket(dropped),
        });
        return;
      }
      final targetTurn = remaining == 0;
      if (targetTurn && !_isLastPrompt(thread, messageId)) {
        _failTurnAction(
          thread,
          StateError('the prompt is not the last turn'),
          TurnAction.edit,
        );
        breadcrumbs('chat.prompt.edit', {
          'outcome': 'partial',
          'dropped': _promptEditBucket(dropped),
        });
        return;
      }
      if (_promptFor(thread, messageId) == null) {
        _failTurnAction(
          thread,
          StateError('the prompt is gone'),
          TurnAction.edit,
        );
        breadcrumbs('chat.prompt.edit', {
          'outcome': 'partial',
          'dropped': _promptEditBucket(dropped),
        });
        return;
      }
      final int? removed;
      try {
        removed = await _undoLastTurn(thread, TurnAction.edit);
      } on Object catch (error, stack) {
        reportChatBug(error, stack, 'a prompt edit');
        if (_currentActivity(epoch) &&
            _sessionActionCurrent(thread, generation)) {
          _failTurnAction(thread, error, TurnAction.edit);
        }
        breadcrumbs('chat.prompt.edit', {
          'outcome': 'refused',
          'dropped': _promptEditBucket(dropped),
        });
        return;
      }
      if (!_currentActivity(epoch) ||
          !_sessionActionCurrent(thread, generation) ||
          _sessionStates[thread]?.reclaimedReason != null) {
        return;
      }
      if (removed == null) {
        breadcrumbs('chat.prompt.edit', {
          'outcome': 'unsupported',
          'dropped': _promptEditBucket(dropped),
        });
        report("This Hermes server can't edit prompts. Update Hermes to edit.");
        return;
      }
      if (removed == 0) {
        // The server answered that it removed nothing: nothing was cut, and
        // the edit is a refusal, not a success.
        _failTurnAction(
          thread,
          StateError('the server removed no turn'),
          TurnAction.edit,
        );
        breadcrumbs('chat.prompt.edit', {
          'outcome': 'refused',
          'dropped': _promptEditBucket(dropped),
        });
        return;
      }
      if (targetTurn) break;
      final after = _promptsAfter(thread, messageId);
      if (after == null || after >= remaining) {
        // The server answered but the chat did not move: stop rather than
        // undo a turn this loop did not ask for.
        _failTurnAction(
          thread,
          StateError('the undo removed nothing'),
          TurnAction.edit,
        );
        breadcrumbs('chat.prompt.edit', {
          'outcome': 'partial',
          'dropped': _promptEditBucket(dropped),
        });
        return;
      }
      remaining = after;
    }
    breadcrumbs('chat.prompt.edit', {
      'outcome': 'prefilled',
      'dropped': _promptEditBucket(dropped),
    });
    _handBackEditedPrompt(thread, plan.text);
  }

  /// Puts [text] in the composer of [thread] when it is still in front;
  /// otherwise keeps it for that chat, as a stop phrase's words are kept, so
  /// another chat's draft is never overwritten.
  void _handBackEditedPrompt(ChatThread thread, String text) {
    if (text.isEmpty) return;
    if (identical(selectedThread, thread)) {
      onPrefill?.call(text);
      return;
    }
    if (!_threads.contains(thread)) return;
    _stopHandBacks.update(
      _ChatControllerVoice(this)._stopKey(thread.id),
      (kept) => '$kept\n$text',
      ifAbsent: () => text,
    );
    // A selection that landed while the undos ran gets it now.
    if (identical(selectedThread, thread)) {
      _ChatControllerVoice(this)._stopHandBackSelected();
    }
  }

  /// Whether the last undoable prompt of [thread] is the one with
  /// [messageId]. A trailing slash command or failed prompt does not make an
  /// earlier prompt "not last": it is cut with the turn below it.
  bool _isLastPrompt(ChatThread thread, String messageId) {
    final last = _lastUndoablePrompt(thread);
    return last != null &&
        (last.id == messageId || messageId.startsWith('${last.id}-'));
  }

  /// The number of dropped turns as a bucket, so a breadcrumb carries no
  /// count that could be read as the chat's size.
  String _promptEditBucket(int dropped) => switch (dropped) {
    0 => '0',
    1 => '1',
    2 || 3 => '2-3',
    _ => '4+',
  };

  /// The branch family the loaded session rows prove for [thread].
  BranchFamily? _branchFamilyOfImpl(ChatThread thread) => _familyOf(
    thread,
    _branchesByParent(),
    {for (final thread in _threads) thread.id: thread},
  );

  /// Every loaded chat's branch family, built from one pass over the list.
  Map<String, BranchFamily> _branchFamiliesImpl() {
    final byId = {for (final thread in _threads) thread.id: thread};
    final byParent = _branchesByParent();
    final families = <String, BranchFamily>{};
    for (final thread in _threads) {
      final family = _familyOf(thread, byParent, byId);
      if (family != null) families[thread.id] = family;
    }
    return families;
  }

  Map<String, List<ChatThread>> _branchesByParent() {
    final byParent = <String, List<ChatThread>>{};
    for (final thread in _threads) {
      final parent = thread.branchParentId;
      if (parent != null) (byParent[parent] ??= <ChatThread>[]).add(thread);
    }
    return byParent;
  }

  BranchFamily? _familyOf(
    ChatThread thread,
    Map<String, List<ChatThread>> byParent,
    Map<String, ChatThread> byId,
  ) {
    final parentId = thread.branchParentId ?? thread.id;
    final parent = thread.branchParentId == null ? thread : byId[parentId];
    final branches = <ChatThread>[
      ...?byParent[parentId],
      if (thread.branchParentId != null && !byId.containsKey(thread.id)) thread,
    ];
    if (parent == null && branches.isEmpty) return null;
    if (thread.branchParentId == null && branches.isEmpty) return null;
    final rows = <BranchFamilyRow>[
      if (parent != null)
        BranchFamilyRow(
          id: parent.id,
          title: parent.title,
          kind: BranchFamilyKind.original,
          current: parent.id == thread.id,
        ),
      for (final branch in branches)
        if (branch.id != parent?.id)
          BranchFamilyRow(
            id: branch.id,
            title: branch.title,
            kind: BranchFamilyKind.branch,
            current: branch.id == thread.id,
          ),
    ];
    // A family of one is not navigation: nothing is proved beyond this chat.
    if (rows.length < 2) return null;
    return BranchFamily(parentId: parentId, rows: rows);
  }

  /// Whether [thread] can be copied into a new chat now: the server knows it
  /// and nothing runs in it.
  bool _canBranchImpl(ChatThread thread) =>
      active &&
      transport != null &&
      transport!.branchSupported != false &&
      _bound.contains(thread) &&
      _sessionStates[thread]?.reclaimedReason == null &&
      !_undoing.containsKey(thread) &&
      !_ChatControllerCheckpoints(this)._actionHolds(thread) &&
      !_moveHolds(thread) &&
      !thread.isReplying &&
      !_turnHeldImpl(thread) &&
      !_queues.containsKey(thread);

  /// How many prompts Hermes holds after the message the flyer id [messageId]
  /// belongs to, or null when [thread] has no such message. A command shown
  /// only here and a prompt that failed are not Hermes' prompts.
  int? _promptsAfter(ChatThread thread, String messageId) {
    final index = thread.messages.lastIndexWhere(
      (m) => m.id == messageId || messageId.startsWith('${m.id}-'),
    );
    if (index < 0) return null;
    return thread.messages.skip(index + 1).where(_isUndoablePrompt).length;
  }

  /// Copies [thread] into a new chat, up to and including the turn of the
  /// message [fromMessageId] (a flyer id), or all of it when null, and opens
  /// the copy.
  Future<void> _branchImpl(ChatThread thread, {String? fromMessageId}) async {
    if (!canBranch(thread)) {
      // The Mac thread menu offers it for any chat of the list.
      if (active && transport != null && thread.isReplying) {
        report('Wait for the reply to finish, then branch the chat.');
      }
      return;
    }
    final dropTurns = fromMessageId == null
        ? 0
        : _promptsAfter(thread, fromMessageId);
    if (dropTurns == null) return;
    final epoch = _activityEpoch;
    final generation = _sessionActionGeneration(thread);
    final profile = _profile;
    final from = fromMessageId == null || dropTurns == 0 ? 'end' : 'message';
    // A tap on a branch whose answer was lost asks for that branch again.
    final attemptKey = (profile, thread.id);
    final attempt = switch (_unconfirmedBranches.remove(attemptKey)) {
      final lost? when lost.isFor(profile, thread, dropTurns) => lost,
      _ => _BranchAttempt(const Uuid().v4(), profile, thread, dropTurns),
    };
    _undoing[thread] = TurnAction.branch;
    _turnProblems.remove(thread);
    notifyListeners();
    BranchedThread? branch;
    Object? failure;
    try {
      branch = await transport!.branchThread(
        thread.id,
        profile: profile,
        dropTurns: dropTurns,
        idempotencyKey: attempt.key,
      );
    } on BranchIncomplete catch (error) {
      failure = error.cause;
      // The copy holds turns it should not; it is not what was asked for.
      unawaited(
        repository
            ?.deleteThread(error.thread.id, profile: profile)
            .catchError((Object _) {}),
      );
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'a chat branch');
      failure = error;
      if (_currentActivity(epoch) &&
          _turnProblemOf(TurnAction.branch, error).kind ==
              TurnProblemKind.unreachable) {
        _unconfirmedBranches[attemptKey] = attempt;
      }
    } finally {
      if (_currentActivity(epoch) &&
          _sessionActionCurrent(thread, generation)) {
        _undoing.remove(thread);
        notifyListeners();
      }
    }
    if (!_currentActivity(epoch) || _profile != profile) return;
    if (failure != null) {
      breadcrumbs('chat.branch', {'outcome': 'failed', 'from': from});
      // Hermes refused, or answered what the app cannot use.
      final problem = _turnProblemOf(TurnAction.branch, failure);
      // Said under the chat's last reply when it is open, in the screen's
      // language. A chat that is not open can only be told through `report`,
      // a plain-text sink, so that one note is worded here in the device's
      // language (a follow-up: make `report` take a kind).
      if (selectedThread != thread) {
        report(problem.text(l10nForPlatformLocale()));
      } else if (_sessionActionCurrent(thread, generation)) {
        _turnProblems[thread] = problem;
        notifyListeners();
      }
      return;
    }
    if (branch == null) {
      breadcrumbs('chat.branch', {'outcome': 'unsupported', 'from': from});
      report("This Hermes server can't branch chats. Update Hermes to branch.");
      return;
    }
    breadcrumbs('chat.branch', {'outcome': 'branched', 'from': from});
    // Not in the loaded list yet: opening fetches it and puts it on top.
    open(
      NotificationTarget(threadId: branch.id, profile: profile),
      fetchMissing: true,
      branchParent: branch.parent,
    );
  }

  /// What to say of a failed [action]: Hermes answered busy (its turn still
  /// runs; nothing was changed), Hermes refused, or it could not be reached.
  TurnActionProblem _turnProblemOf(TurnAction action, Object error) {
    final kind = switch (error) {
      GatewayRpcException(code: 4009) => TurnProblemKind.busy,
      GatewayRpcException() ||
      FormatException() ||
      StateError() => TurnProblemKind.rejected,
      _ => TurnProblemKind.unreachable,
    };
    return TurnActionProblem(action, kind);
  }

  /// Says under the last reply why taking back its turn failed. The error
  /// itself is meant for developers, so only its kind goes to the crumb.
  void _failTurnAction(ChatThread thread, Object error, TurnAction action) {
    final problem = _turnProblemOf(action, error);
    breadcrumbs('chat.undo.failed', {
      'cause': switch (problem.kind) {
        TurnProblemKind.busy => 'busy',
        TurnProblemKind.rejected => 'rejected',
        TurnProblemKind.unreachable => 'unreachable',
      },
    });
    _turnProblems[thread] = problem;
    notifyListeners();
  }

  /// The retry or edit running on the last turn of [thread], or why the last
  /// one failed.
  TurnActionStatus _turnActionStatusImpl(ChatThread thread) => TurnActionStatus(
    running: _undoing[thread],
    problem: _turnProblems[thread],
    held: _turnHeldImpl(thread),
  );

  /// Drops the last turn of [thread] on the server and then here. Null when
  /// the server cannot undo; 0 when it answered that it removed nothing.
  Future<int?> _undoLastTurn(ChatThread thread, TurnAction action) async {
    final epoch = _activityEpoch;
    final generation = _sessionActionGeneration(thread);
    _undoing[thread] = action;
    _turnProblems.remove(thread);
    notifyListeners();
    if (!_currentActivity(epoch) ||
        !_sessionActionCurrent(thread, generation) ||
        _sessionStates[thread]?.reclaimedReason != null) {
      return 0;
    }
    final int? removed;
    try {
      removed = await transport!.undoLastTurn(
        thread.id,
        profile: _profile,
        retry: action == TurnAction.retry,
      );
    } finally {
      if (_currentActivity(epoch) &&
          _sessionActionCurrent(thread, generation)) {
        _undoing.remove(thread);
        notifyListeners();
      }
    }
    if (!_currentActivity(epoch) ||
        !_sessionActionCurrent(thread, generation) ||
        _sessionStates[thread]?.reclaimedReason != null) {
      return removed;
    }
    if (removed == null) return null;
    // Nothing was removed: do not cut the chat anyway.
    if (removed == 0) return 0;
    final start = thread.messages.lastIndexWhere(_isUndoablePrompt);
    if (start < 0) return removed;
    thread.messages.removeRange(start, thread.messages.length);
    await controllerFor(thread)
        .setMessages(_ChatControllerCheckpoints(this)._flyerOf(thread));
    if (!_currentActivity(epoch) ||
        !_sessionActionCurrent(thread, generation) ||
        _sessionStates[thread]?.reclaimedReason != null) {
      return removed;
    }
    // The server dropped the turn and so did this chat: the next reply the
    // user sends here replaces it.
    _regenerating.add(thread);
    notifyListeners();
    return removed;
  }
}

/// What the row under a branched chat's header knows, in memory only: which
/// original Hermes said is gone, which chat a tap resolved, and which taps
/// are waiting for an answer. Nothing here is stored, logged or put in a
/// breadcrumb; the breadcrumb of a tap carries its outcome alone.
class _BranchParentData {
  /// Originals Hermes answered "not found" for, by (profile, original id).
  final deleted = <(String, String)>{};

  /// The chat a tap opened for an original, by (profile, original id): a
  /// compressed original opens its tip, and the row names that.
  final tips = <(String, String), String>{};

  /// Branches (profile, id) whose original is being read
  /// ([BranchParentStatus.opening]) or whose last read got no usable answer
  /// ([BranchParentStatus.unreachable]).
  final reads = <(String, String), BranchParentStatus>{};

  /// Counts the times a read in flight stopped being wanted.
  var run = 0;

  /// Drops everything, and every read in flight with it.
  void clear() {
    run++;
    deleted.clear();
    tips.clear();
    reads.clear();
  }

  /// Drops the reads in flight, and keeps what Hermes said.
  void dropReads() {
    run++;
    reads.removeWhere((_, status) => status == BranchParentStatus.opening);
  }
}

/// Opening the chat a branch was copied from.
extension _ChatControllerBranchParent on ChatController {
  /// How long a tap waits for Hermes before it ends in unreachable.
  static const _answerWithin = Duration(seconds: 10);

  (String, String) _branchKey(ChatThread thread) => (_profile ?? '', thread.id);

  BranchParentStatus? _branchParentStatusImpl(ChatThread thread) {
    final parent = thread.branchParentId;
    if (parent == null) return null;
    final data = _branchParent;
    final read = data.reads[_branchKey(thread)];
    if (read == BranchParentStatus.opening) return read;
    // Deleted is terminal, and one original can have several branches.
    return data.deleted.contains((_profile ?? '', parent))
        ? BranchParentStatus.deleted
        : read ?? BranchParentStatus.resting;
  }

  /// The original's title when the loaded list holds it, under the id the
  /// branch names or the tip a tap resolved it to, and the row has one.
  String? _branchParentTitleImpl(ChatThread thread) {
    final parent = thread.branchParentId;
    if (parent == null) return null;
    final tip = _branchParent.tips[(_profile ?? '', parent)];
    ChatThread? loaded(String? id) =>
        _threads.where((t) => t.id == id).firstOrNull;
    final title = (loaded(tip) ?? loaded(parent))?.title;
    return title == null || title.trim().isEmpty ? null : title;
  }

  /// Reads where the original ends and opens it. The answer counts only if,
  /// when it lands, the app is as the tap saw it and the branch is still the
  /// chat in front; otherwise nothing opens.
  Future<void> _openBranchParentImpl(ChatThread thread) async {
    final parent = thread.branchParentId;
    final repository = this.repository;
    if (parent == null || repository == null || !canOpenBranchParent(thread)) {
      return;
    }
    final data = _branchParent;
    final key = _branchKey(thread);
    final profile = _profile;
    final epoch = _activityEpoch;
    final run = data.run;
    data.reads[key] = BranchParentStatus.opening;
    notifyListeners();

    String? tip;
    var failed = false;
    try {
      tip = await repository
          .latestDescendant(parent, profile: profile)
          .timeout(_answerWithin);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'opening the original chat');
      failed = true;
    }
    if (disposed) return;

    final wanted =
        data.run == run && _currentActivity(epoch) && selectedId == thread.id;
    if (data.run == run) data.reads.remove(key);
    final String outcome;
    if (!wanted) {
      outcome = 'dropped';
    } else if (failed) {
      data.reads[key] = BranchParentStatus.unreachable;
      outcome = 'unreachable';
    } else if (tip == null) {
      data.deleted.add((profile ?? '', parent));
      outcome = 'deleted';
    } else {
      data.tips[(profile ?? '', parent)] = tip;
      open(
        NotificationTarget(threadId: tip, profile: profile),
        fetchMissing: true,
      );
      outcome = 'opened';
    }
    breadcrumbs('chat.branch_parent.open', {'outcome': outcome});
    notifyListeners();
  }
}
