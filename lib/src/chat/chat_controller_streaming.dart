part of 'chat_controller.dart';

/// How many times a reply that lost its connection is picked up again by the
/// timer before it waits for the app coming to the front or the chat opening.
const _maxReconnectTries = 40;

/// Follow-up turns and mapping streamed events into chat messages.
extension _ChatControllerStreaming on ChatController {
  /// The prompt [reply] answers: the user message before it, which the turn
  /// Hermes ran ahead of it goes in front of. The server stores it there too.
  ChatMessage _promptOf(ChatThread thread, ChatMessage reply) {
    final at = thread.messages.indexOf(reply);
    final user = thread.messages
        .take(at < 0 ? thread.messages.length : at)
        .toList()
        .lastIndexWhere((m) => m.role == ChatRole.user);
    return user < 0 ? reply : thread.messages[user];
  }

  /// An event of the turn Hermes ran on its own ahead of the prompt that
  /// [reply] answers. It streams into a reply of its own, in front of the
  /// prompt, while [reply] keeps waiting for its turn; the turn's end closes
  /// it. The turn belongs to the send: its end does not settle the queue or
  /// touch a stop in flight.
  void _onOwnTurnEvent(
    ChatThread thread,
    ChatMessage reply,
    _OwnTurn own,
    ChatEvent event,
    String? profile,
  ) {
    if (_onMoaEvent(thread, own.open, event, profile)) return;
    if (_onConnectorOperation(thread, event, profile) ||
        _onBillingEvent(thread, event, profile) ||
        _onReactionEvent(thread, event, profile) ||
        _onTodoEvent(thread, event, profile) ||
        _onSideResult(thread, event, profile) ||
        _onProcessOutput(thread, event, profile) ||
        _onUsageEvent(thread, event, profile) ||
        _ChatControllerCheckpoints(this)
            ._onContextEvent(thread, event, profile) ||
        _onSessionEvent(thread, event, profile) ||
        _onWarning(thread, event, profile)) {
      return;
    }
    // The transport takes an idle report for the turn's end only once the turn
    // has begun; so does this. An approval alone does not begin it.
    if (beginsTurn(event)) own.began = true;
    final asks =
        event is ApprovalRequested ||
        event is ClarifyRequested ||
        event is VaultRequested ||
        event is UnsupportedRequested;
    if (own.open == null &&
        (opensTurn(event) ||
            asks ||
            // A snapshot of a turn already running, and a failure before any
            // frame of it, are the turn's too.
            (event is ReplyRebuilt || event is ReplyErrored) &&
                own.last == null)) {
      own.open = own.last = _insertReply(
        thread,
        before: _promptOf(thread, reply),
      );
    }
    final open = own.open;
    if (open == null) {
      // Nothing of the turn is on screen to carry it.
      if (event is SubagentUpdated) {
        // A background agent's frame still belongs in the roster.
        _ChatControllerSubagents(this)._feedSubagent(thread, event.subagent);
      }
      final last = own.last;
      switch (event) {
        case ReplyCompleted() when last?.settledWithoutCompletion ?? false:
          // The turn settled on an idle report; its completion comes late.
          _onReplyEvent(
            thread,
            last!,
            event,
            profile,
            announce: event.failed,
            settles: false,
          );
          last.settledWithoutCompletion = false;
        case InputRequestsCancelled() || InputRequestExpired():
          if (last != null) {
            _onReplyEvent(thread, last, event, profile, announce: false);
          }
        case ReplyErrored(:final message):
          // The turn failed with no reply to show it; the hold of the send in
          // flight is not its to end.
          if (message.isNotEmpty) report(message);
        case SessionInfo(:final storedSessionId?) when storedSessionId != '':
          _onSessionInfo(
            thread,
            SessionInfo(storedSessionId: storedSessionId),
            settle: false,
          );
        case ThreadTitled(:final title):
          _titled(thread, title);
          notifyListeners();
        case ThreadNeedsRefetch():
          _refetch.add(thread);
          _invalidateMoaReferences(thread);
        default:
          break;
      }
      return;
    }
    final idle = event is SessionInfo && event.running == false;
    if (idle && !own.began) {
      // Hermes may still wait on what the turn asked: only a re-keyed id goes
      // on.
      if (event.storedSessionId case final stored? when stored != '') {
        _onSessionInfo(
          thread,
          SessionInfo(storedSessionId: stored),
          settle: false,
        );
      }
      return;
    }
    _onReplyEvent(thread, open, event, profile, settles: false, ownTurn: true);
    if (event is ReplyCompleted || idle) own.open = null;
  }

  /// Ends the reply of the turn Hermes ran on its own when the send is over:
  /// settled when the send ended well, failed when it gave up. A failure is
  /// announced here only when the prompt's reply, which announces its own, is
  /// no longer pending to do so.
  void _closeOwnTurn(
    ChatThread thread,
    _OwnTurn own,
    String? profile, {
    required bool failed,
    required bool announceFailure,
  }) {
    final epoch = _activityEpoch;
    final open = own.open;
    own.open = null;
    if (open != null) _finishMoaTurn(thread, open);
    if (open == null || !open.isPending) return;
    _updateReply(
      thread,
      open,
      () => failed
          ? failReply(open, null)
          : applyReplyEvent(open, const SessionInfo(running: false)),
    );
    _forgetSettledProgress(open);
    if (!_currentActivity(epoch)) return;
    if (failed && announceFailure) {
      _announce(thread, const ReplyCompleted('', failed: true), profile);
    }
  }

  /// [thread]'s turn can no longer be followed, so nothing would end what the
  /// Lock Screen and the watch show of it.
  void _abandon(ChatThread thread) {
    liveActivities?.abandon(thread);
    _watchSource?.abandon(thread);
  }

  void _stopFollowing() {
    _cancelOwnedSubscription();
    toolProgress.clear();
    _clearBilling();
    _clearReactions();
    _clearTodo();
    _clearConnectors();
    _clearMoa();
    for (final controller in _usage.values) {
      controller.dispose();
    }
    _usage.clear();
    _ChatControllerCheckpoints(this)._detachActionUsage();
    for (final state in _sideResults.values) {
      state.dispose();
    }
    _sideResults.clear();
    for (final state in _processOutputs.values) {
      state.clear();
    }
    _processOutputs.clear();
    for (final decisions in _memoryDecisions.values) {
      decisions.dispose();
    }
    _memoryDecisions.clear();
    _ownedBindings.clear();
    _sessionActionGenerations.clear();
    _sessionStates.clear();
    _reclaimedQueueReview.clear();
    for (final state in _warnings.values) {
      state.clear();
    }
    _warnings.clear();
    _warningGenerations.clear();
    // A turn nobody listens to any more can no longer say it ended.
    for (final thread in _threads) {
      if (_followingIds.contains(thread.id) && !_sending.containsKey(thread)) {
        _abandon(thread);
      }
    }
    for (final subscription in _following) {
      subscription.cancel();
    }
    _following.clear();
    _followingIds.clear();
    _followByThread.clear();
  }

  /// A turn another client submitted carries no user message on the wire: the
  /// gateway streams only what the agent produced, and the prompt lives in the
  /// stored history alone. When such a turn ends here, the thread is read
  /// again so the prompt the other side sent appears in the transcript.
  void _refetchForeignTurn(ChatThread thread) {
    if (_sending.containsKey(thread)) return;
    _refetch.add(thread);
    _refetchIfIdle(thread);
  }

  /// Hermes can chain turns on its own once a reply ended (a goal that goes
  /// on, a queued prompt); each one gets a reply of its own.
  ///
  /// [adoptLost]: this follow-up is the pick-up that follows a reply settled as
  /// lost ([_afterLossSettle]). Its first turn, or its first completion, is the
  /// settled reply's own (the turn went on, or finished) and fills that bubble;
  /// anything later, such as another client's prompt on the same session, gets a
  /// bubble of its own.
  void _followUps(
    ChatTransport transport,
    ChatThread thread,
    String? profile, {
    bool adoptLost = false,
  }) {
    _listenOwnedSessions();
    if (_sessionStates[thread]?.reclaimedReason != null) return;
    if (!active || _profile != profile || !_threads.contains(thread)) return;
    final epoch = _activityEpoch;
    final threadId = thread.id;
    if (!_followingIds.add(threadId)) return;
    // A reply that lost its connection takes what the server still runs back
    // into itself: the turn has one bubble, never a second one beside it.
    ChatMessage? reply = _reconnectingReply(thread);
    var heldByLoss = false;
    var mayAdopt = adoptLost;
    // The pick-up is only the settled reply's own for a short while.
    final adoptTimer = adoptLost
        ? Timer(lostAdoptWindow, () => mayAdopt = false)
        : null;
    late final StreamSubscription<ChatEvent> subscription;
    void end([Object? error]) {
      if (!_currentActivity(epoch)) return;
      adoptTimer?.cancel();
      _following.remove(subscription);
      _followingIds.remove(thread.id);
      if (_followByThread[threadId] == subscription) {
        _followByThread.remove(threadId);
      }
      final pending = reply;
      if (pending != null && pending.isPending) {
        // Still not reached, or reached and lost again: the turn may run on.
        // A stream that ended quietly before saying anything changes nothing.
        if (isConnectionLost(error) ||
            (error == null && pending.reconnecting)) {
          _diag.holdAgain(thread);
          _holdForReconnect(thread, pending);
          return;
        }
      }
      if (error != null || !_sending.containsKey(thread)) {
        _discardWarnings(thread);
      }
      if (!disposed) notifyListeners();
      if (pending != null) _finishMoaTurn(thread, pending);
      if (pending != null && pending.isPending) {
        _diag.endedHeld(
          thread,
          outcome: 'failed',
          error: error,
          queued: _queues[thread]?.length ?? 0,
        );
        // The queue rule after any failed reply: halted, so what waits in it
        // stays and nothing is sent by itself.
        _turnEnded(thread, halted: true);
        final loss = replyLossOf(error);
        if (loss != null) {
          breadcrumbs('chat.reply.settled', {'reason': loss.name});
        }
        _updateReply(
          thread,
          pending,
          () => loss == null
              ? failReply(pending, error)
              : settleLost(pending, loss),
        );
        _forgetSettledProgress(pending);
        if (!_currentActivity(epoch)) return;
        _announce(thread, const ReplyCompleted('', failed: true), profile);
        // What the server did with the turn is in its history: read it again,
        // and the settled reply is kept only while the history has no answer.
        if (loss != null) _afterLossSettle(thread, transport, profile);
        // Whether the server still runs it decides if the actions come back.
        if (pending.serverMayRun) unawaited(refreshActive());
      }
    }

    subscription = transport
        .followUps(threadId, profile: profile)
        .listen(
          (event) {
            if (!_currentActivity(epoch)) return;
            _diag.follow(thread, event);
            if (reply == null && opensTurn(event)) {
              // A stop in flight may be aimed at the turn this opens a reply
              // for (a folded prompt's), so the hold stays.
              final lost = mayAdopt ? _lostReply(thread) : null;
              mayAdopt = false;
              if (lost != null) {
                // The turn the server was thought to have lost goes on: it
                // fills the reply that was settled for it, and the queue stays
                // paused behind it, as it was when that reply was settled.
                _resumeLost(thread, lost);
                reply = lost;
                heldByLoss = true;
              } else {
                reply = _addPlaceholder(thread);
              }
            }
            if (reply == null && mayAdopt && event is ReplyCompleted) {
              // The turn the settled reply stood for finished meanwhile: its
              // result belongs in that bubble. The queue stays paused.
              mayAdopt = false;
              if (_lostReply(thread) case final lost?) {
                // The settle told the person the reply failed. A completion
                // that proves it did not is told once, as the success it is
                // (it replaces the failure in the tray); one that failed
                // again is not told twice.
                _onReplyEvent(
                  thread,
                  lost,
                  event,
                  profile,
                  announce: !event.failed,
                );
                return;
              }
            }
            if (reply == null && event is ReplyCompleted && !event.failed) {
              // The turn this thread's last reply was settled failed on has
              // finished after all: its completion proves it, so it fills that
              // bubble instead of a new one, and the failure note goes with the
              // completion. A failed completion is not news to it and is left
              // to the idle path, which does not add a second note. Only a
              // reply the client settled on a stream that ended is its
              // (`_failedReply`): an answer of another turn, arriving without a
              // start, never fills a bubble whose turn the server answered.
              reply = _failedReply(thread);
            }
            final current = reply;
            if (current == null) {
              _onIdleEvent(thread, event, profile);
              return;
            }
            if (current.reconnecting) {
              // Something came over the new connection: the loss is over.
              _updateReply(thread, current, () {
                current.reconnecting = false;
                current.reconnectIdle = false;
              });
              _reconnectTimers.remove(thread)?.cancel();
              _reconnectTries.remove(thread);
            }
            // Read before the event settles the hold: an idle report that ends
            // a turn the user stopped is a stop, not a completion.
            final stoppedByUser = switch (_holdOf(thread)) {
              _Hold.stopping || _Hold.paused => true,
              _ => false,
            };
            _onReplyEvent(thread, current, event, profile);
            if (!_currentActivity(epoch)) return;
            if (event is ReplyCompleted) {
              _diag.endedHeld(
                thread,
                outcome: event.failed
                    ? 'failed'
                    : event.stopped
                    ? 'stopped'
                    : 'completed',
                error: null,
                queued: _queues[thread]?.length ?? 0,
              );
              reply = null;
              final drain = _turnEnded(
                thread,
                halted: event.failed || event.stopped || heldByLoss,
              );
              heldByLoss = false;
              if (drain) _awaitSettle(thread);
              _refetchForeignTurn(thread);
              unawaited(refreshActive());
            } else if (event is SessionInfo && event.running == false) {
              // The session reports the turn over without a completion. It is
              // closed all the same, so the next chained turn gets a reply of
              // its own, and the queue goes on now that the session settled.
              _diag.endedHeld(
                thread,
                outcome: current.status == MessageStatus.error
                    ? 'failed'
                    : stoppedByUser
                    ? 'stopped'
                    : 'completed',
                error: null,
                queued: _queues[thread]?.length ?? 0,
              );
              reply = null;
              final drain = _turnEnded(
                thread,
                halted: current.status == MessageStatus.error || heldByLoss,
                idleOnly: true,
              );
              heldByLoss = false;
              if (drain) _drainQueue(thread);
              _refetchForeignTurn(thread);
              unawaited(refreshActive());
            }
          },
          onError: end,
          onDone: end,
          cancelOnError: true,
        );
    _following.add(subscription);
    _followByThread[threadId] = subscription;
  }

  /// An event on the follow-ups while no reply is open. It is about the
  /// thread, or a completion for the reply a turn ended without.
  void _onIdleEvent(ChatThread thread, ChatEvent event, String? profile) {
    if (_onMoaEvent(thread, null, event, profile)) return;
    if (_onConnectorOperation(thread, event, profile) ||
        _onBillingEvent(thread, event, profile) ||
        _onReactionEvent(thread, event, profile) ||
        _onTodoEvent(thread, event, profile) ||
        _onSideResult(thread, event, profile) ||
        _onProcessOutput(thread, event, profile) ||
        _onUsageEvent(thread, event, profile) ||
        _ChatControllerCheckpoints(this)
            ._onContextEvent(thread, event, profile) ||
        _onSessionEvent(thread, event, profile) ||
        _onWarning(thread, event, profile)) {
      return;
    }
    switch (event) {
      case SessionInfo(:final running):
        // The turn a stop in flight was aimed at ended with no reply open.
        if (running == false) _turnEnded(thread, idleOnly: true);
        _onSessionInfo(thread, event);
      case ThreadTitled(:final title):
        _titled(thread, title);
        notifyListeners();
      case ReviewSummarized():
        _onReviewSummary(thread, event);
      case SubagentUpdated():
        _ChatControllerSubagents(this)._feedSubagent(thread, event.subagent);
        final owner = _subagentOwner(thread, event);
        if (owner == null) return;
        _updateReply(thread, owner, () => applyReplyEvent(owner, event));
      case ThreadNeedsRefetch():
        _refetch.add(thread);
        _refetchIfIdle(thread);
        _invalidateMoaReferences(thread);
      case ReplyErrored(:final message):
        // A failure with no reply open to show it, from a turn that never
        // began. It pauses the queue like any failure, and says so.
        _settleTimers.remove(thread)?.cancel();
        _turnEnded(thread, halted: true);
        if (message.isNotEmpty) report(message);
      case ReplyCompleted():
        final settled = _settledReply(thread);
        if (settled == null) return;
        // The settle announced this reply already; a failure is news.
        _onReplyEvent(thread, settled, event, profile, announce: event.failed);
        settled.settledWithoutCompletion = false;
      default:
        break;
    }
  }

  /// Puts what the background review saved under the reply it read: the
  /// latest one that has finished. The review runs after its turn, so a reply
  /// still being written ([open]) is the next turn's.
  void _onReviewSummary(
    ChatThread thread,
    ReviewSummarized event, {
    ChatMessage? open,
  }) {
    for (final message in thread.messages.reversed) {
      if (message.role != ChatRole.assistant) continue;
      if (identical(message, open) || message.isPending) continue;
      _updateReply(thread, message, () => applyReplyEvent(message, event));
      return;
    }
  }

  /// The reply that spawned the subagent [event] names. A child delegated
  /// in the background outlives that reply, so its later frames arrive on
  /// the follow-ups, between turns or during another one.
  ChatMessage? _subagentOwner(ChatThread thread, SubagentUpdated event) {
    for (final message in thread.messages.reversed) {
      if (message.subagents.any((s) => s.id == event.subagent.id)) {
        return message;
      }
    }
    return null;
  }

  /// The reply of [thread] that lost its connection while its turn may still
  /// run on the server, if there is one: what a pick-up feeds instead of
  /// opening a reply of its own.
  ChatMessage? _reconnectingReply(ChatThread thread) {
    for (final message in thread.messages.reversed) {
      if (message.role != ChatRole.assistant) continue;
      return message.reconnecting && message.isPending ? message : null;
    }
    return null;
  }

  /// After a reply was settled because the server no longer has its turn (or
  /// could not say): the thread is read again at once, and picked up again, so
  /// a turn that goes on, or finished, fills the same bubble instead of a
  /// second one on the next open. A pick-up that finds nothing running closes
  /// without events and the notice stays.
  void _afterLossSettle(
    ChatThread thread,
    ChatTransport? transport,
    String? profile,
  ) {
    _refetch.add(thread);
    _refetchIfIdle(thread);
    if (transport != null) {
      _followUps(transport, thread, profile, adoptLost: true);
    }
  }

  /// The reply of [thread] that was settled as lost and is its last assistant
  /// message, if there is one: what a pick-up feeds when the turn it settled
  /// shows signs of life again.
  ChatMessage? _lostReply(ChatThread thread) {
    for (final message in thread.messages.reversed) {
      if (message.role != ChatRole.assistant) continue;
      return message.loss != null && message.status == MessageStatus.error
          ? message
          : null;
    }
    return null;
  }

  /// Takes the settled [reply] back as a turn that runs: the notice goes, and
  /// the reply is pending again with what it had.
  void _resumeLost(ChatThread thread, ChatMessage reply) {
    _queueTurnReady.remove(thread);
    _queueSettled.remove(thread);
    _settleTimers.remove(thread)?.cancel();
    _updateReply(thread, reply, () {
      reply.loss = null;
      reply.error = null;
      reply.failure = null;
      reply.lateCompletionExpected = false;
      reply.serverMayRun = false;
      reply.status = reply.content.isEmpty && reply.sealedProse.isEmpty
          ? MessageStatus.thinking
          : MessageStatus.streaming;
    });
  }

  /// Keeps [reply], whose connection was lost, as it is and says so, instead of
  /// failing it: its text and running tool calls stay, no error is shown or
  /// announced, the queue keeps waiting behind it, and Retry, Edit and Branch
  /// stay off, since the turn is still running. While the chat is open it is
  /// picked up again every [reconnectRetry], up to [_maxReconnectTries] times;
  /// then the note says nothing is being tried any more
  /// ([ChatMessage.reconnectIdle]). The app coming to the front, the chat being
  /// opened and a stop that reaches the server try again at once.
  void _holdForReconnect(ChatThread thread, ChatMessage reply) {
    if (!active) return;
    final first = !reply.reconnecting;
    _updateReply(thread, reply, () => markReconnecting(reply));
    if (!_currentActivity(_activityEpoch)) return;
    if (first) {
      _reconnectTries.remove(thread);
      breadcrumbs('chat.reply.reconnecting');
    }
    _reconnectTimers.remove(thread)?.cancel();
    // Only the chat in front is tried by itself; opening another one tries it.
    // Until then the note must not claim that something is trying.
    if (selectedThread != thread) {
      if (!reply.reconnectIdle) {
        _updateReply(thread, reply, () => reply.reconnectIdle = true);
      }
      return;
    }
    final tries = _reconnectTries[thread] ?? 0;
    if (tries >= _maxReconnectTries) {
      if (!reply.reconnectIdle) {
        _updateReply(thread, reply, () => reply.reconnectIdle = true);
      }
      return;
    }
    _reconnectTries[thread] = tries + 1;
    _reconnectTimers[thread] = Timer(reconnectRetry, () {
      _reconnectTimers.remove(thread);
      if (!active || !_threads.contains(thread)) return;
      final waiting = _reconnectingReply(thread);
      if (waiting == null) return;
      if (selectedThread != thread) {
        // Left meanwhile: opening it tries again, and until then nothing does.
        _updateReply(thread, waiting, () => waiting.reconnectIdle = true);
        return;
      }
      _pickUp(thread, retry: true);
    });
  }

  /// Forgets what the timer tried, for a try the person or the app asked for:
  /// the note says it is trying again.
  void _restartReconnect(ChatThread thread) {
    _reconnectTries.remove(thread);
    final reply = _reconnectingReply(thread);
    if (reply != null && reply.reconnectIdle) {
      _updateReply(thread, reply, () => reply.reconnectIdle = false);
    }
  }

  /// Ends the timers of every reply that lost its connection.
  void _cancelReconnects() {
    for (final timer in _reconnectTimers.values) {
      timer.cancel();
    }
    _reconnectTimers.clear();
    _reconnectTries.clear();
  }

  /// The reply a turn ended without its completion, which a completion
  /// arriving later belongs to. Only the thread's last assistant message can
  /// be it: once another turn started, a completion is not its.
  ChatMessage? _settledReply(ChatThread thread) {
    for (final message in thread.messages.reversed) {
      if (message.role != ChatRole.assistant) continue;
      return message.settledWithoutCompletion ? message : null;
    }
    return null;
  }

  /// The reply of [thread] that was settled as failed and may still find the
  /// turn finished, as a pick-up of the session can prove: only the thread's
  /// last assistant message, only one the client itself settled on its
  /// evidence of a stream that ended ([ChatMessage.lateCompletionExpected]),
  /// and never one whose turn the server is known not to have (a loss says so,
  /// and a missing profile never had one).
  ChatMessage? _failedReply(ChatThread thread) {
    for (final message in thread.messages.reversed) {
      if (message.role != ChatRole.assistant) continue;
      return message.status == MessageStatus.error &&
              message.lateCompletionExpected &&
              message.loss == null &&
              message.failure != ReplyFailure.profileUnavailable
          ? message
          : null;
    }
    return null;
  }

  /// Follows the session's stored id when compression rotates it, and
  /// settles the queue when the session reports it is no longer running.
  void _onSessionInfo(
    ChatThread thread,
    SessionInfo info, {
    bool settle = true,
  }) {
    final stored = info.storedSessionId;
    if (stored != null && stored.isNotEmpty && stored != thread.id) {
      if (_bound.contains(thread)) {
        _retargetBoundThread(thread, stored);
      } else {
        _bindThread(thread, stored);
      }
    }
    if (info.running == false) _queueSettled.add(thread);
    if (info.running == true) _queueSettled.remove(thread);
    if (settle && info.running == false) _settle(thread);
  }

  /// Takes [reply] out of the transcript, for a prompt the server folded into
  /// the turn already running: no reply of its own was shown for it.
  void _removeReply(ChatThread thread, ChatMessage reply) {
    final before = chatMessageToFlyer(reply);
    thread.messages.remove(reply);
    notifyListeners();
    syncMessage(controllerFor(thread), before, const []);
  }

  /// Reads the thread again once it asked for that and no reply is pending.
  void _refetchIfIdle(ChatThread thread) {
    if (thread.isReplying || !_refetch.remove(thread)) return;
    unawaited(refreshThread(thread.id));
  }

  void _onReplyEvent(
    ChatThread thread,
    ChatMessage reply,
    ChatEvent event,
    String? profile, {
    bool announce = true,
    bool settles = true,
    bool ownTurn = false,
  }) {
    final epoch = _activityEpoch;
    if (!_currentActivity(epoch)) return;
    // A running call's own progress is not the reply's: it goes to the store
    // the card listens to, so no message changes and no chat listener fires.
    if (event case ToolProgressUpdated()) {
      _onToolProgress(reply, event);
      return;
    }
    if (opensTurn(event)) _beginMoaTurn(thread, reply);
    if (_onMoaEvent(thread, reply, event, profile)) return;
    if (_onConnectorOperation(thread, event, profile) ||
        _onBillingEvent(thread, event, profile) ||
        _onReactionEvent(thread, event, profile) ||
        _onTodoEvent(thread, event, profile) ||
        _onSideResult(thread, event, profile) ||
        _onProcessOutput(thread, event, profile) ||
        _onUsageEvent(thread, event, profile) ||
        _ChatControllerCheckpoints(this)
            ._onContextEvent(thread, event, profile) ||
        _onSessionEvent(thread, event, profile) ||
        _onWarning(thread, event, profile)) {
      return;
    }
    if (event is ReplyCompleted ||
        event is ReplyErrored ||
        event is PromptFolded ||
        event is SessionInfo && event.running == false) {
      _finishMoaTurn(thread, reply);
    }
    var announced = event;
    switch (event) {
      case WorkspaceBound():
        _workspaceBoundImpl(thread, event);
      case ThreadBound(:final threadId):
        _bindThread(thread, threadId);
        _workspaceCreated(thread);
        _syncTodo(thread, profile);
        _syncOwnedSession(thread, profile);
        _syncConnector(thread, profile);
        if (!_currentActivity(epoch)) return;
        final source = transport;
        final binding = source is OwnedSessionTransport
            ? (source as OwnedSessionTransport).ownedSessionFor(
                thread.id,
                profile: profile,
              )
            : null;
        if (binding != null && (profile?.isNotEmpty ?? false)) {
          _adoptBilling((profile, thread.id), binding);
        }
      case ThreadTitled(:final title):
        _titled(thread, title);
        notifyListeners();
      case ReplyStarted() ||
          UnsolicitedEvent() ||
          PromptAcknowledged() ||
          PromptAccepted():
      case ConnectorOperationReceived() ||
          BillingVerificationReceived() ||
          MessageReactionsUpdated() ||
          SessionAcknowledgementReported() ||
          SideResultReceived() ||
          MoaUpdated() ||
          ProcessOutputReceived() ||
          SessionUsageUpdated() ||
          ToolRiskFlagged() ||
          NoticeShown() ||
          NoticeCleared() ||
          TodoUpdated() ||
          SessionControlUpdated() ||
          SessionControlUnavailable() ||
          SessionWaitUpdated() ||
          ContextCompacted() ||
          SessionReclaimed() ||
          SessionResumeProgress() ||
          WarningScopeDiscarded() ||
          ToolProgressUpdated():
        break;
      case PromptFolded():
        _removeReply(thread, reply);
      case SessionInfo():
        final wasPending = reply.isPending;
        _updateReply(thread, reply, () => applyReplyEvent(reply, event));
        if (!_currentActivity(epoch)) return;
        _onSessionInfo(thread, event, settle: settles);
        if (wasPending && !reply.isPending) {
          // The turn ended without a completion, which the notifications wait
          // for: tell them how it ended.
          announced = ReplyCompleted(
            reply.content,
            failed: reply.status == MessageStatus.error,
            stopped: switch (_holdOf(thread)) {
              _Hold.stopping || _Hold.paused => true,
              _ => false,
            },
          );
        }
      case ThreadNeedsRefetch():
        _refetch.add(thread);
        _invalidateMoaReferences(thread);
      case ReviewSummarized():
        _onReviewSummary(thread, event, open: reply);
      case SubagentUpdated():
        _ChatControllerSubagents(this)._feedSubagent(thread, event.subagent);
        final owner = _subagentOwner(thread, event) ?? reply;
        _updateReply(thread, owner, () => applyReplyEvent(owner, event));
      case ReplyErrored() ||
          ReplyStatus() ||
          InputRequestsCancelled() ||
          ReplyRebuilt():
        _updateReply(thread, reply, () => applyReplyEvent(reply, event));
      case ReplyDelta() ||
          ReplyCheckpoint() ||
          ReasoningUpdated() ||
          ToolPreparing() ||
          ToolStarted() ||
          ToolFinished() ||
          ReplyCompleted() ||
          ApprovalRequested() ||
          ClarifyRequested() ||
          VaultRequested() ||
          UnsupportedRequested() ||
          InputRequestExpired():
        _updateReply(thread, reply, () => applyReplyEvent(reply, event));
        if (event case ToolStarted(:final id, :final runtimeId)) {
          _warningState(thread, runtimeId);
          final generation = _warningGeneration(thread);
          final index = reply.toolCalls.lastIndexWhere(
            (call) => call.id == id && call.runtimeId == runtimeId,
          );
          if (index >= 0) {
            _updateReply(
              thread,
              reply,
              () => reply.toolCalls = [...reply.toolCalls]
                ..[index] = reply.toolCalls[index].copyWith(
                  warningGeneration: generation,
                ),
            );
          }
          _attachRisk(thread, reply, id, runtimeId);
        }
    }
    if (!_currentActivity(epoch)) return;
    if (event is ToolFinished ||
        event is ReplyCompleted ||
        event is SessionInfo ||
        event is ReplyRebuilt ||
        event is PromptFolded) {
      _forgetSettledProgress(reply);
    }
    _refetchIfIdle(thread);
    _announce(thread, announced, profile, notify: announce, ownTurn: ownTurn);
  }

  /// Records [event] for the card of the call it names, if that call is still
  /// running. A frame for a call that has settled (or that this reply does not
  /// show) clears anything held for its id and is otherwise ignored, so a late
  /// frame can never draw a bar under a finished call.
  void _onToolProgress(ChatMessage reply, ToolProgressUpdated event) {
    final at = reply.toolCalls.indexWhere((call) => call.id == event.toolId);
    final call = at < 0 ? null : reply.toolCalls[at];
    final sameRuntime =
        call == null ||
        call.runtimeId.isEmpty ||
        event.runtimeId.isEmpty ||
        call.runtimeId == event.runtimeId;
    if (call == null ||
        !sameRuntime ||
        call.status != ToolCallStatus.running ||
        call.preparing ||
        // Nothing the card could draw (a bare progress/total): a report that
        // says the same twice a second must neither store nor notify, and an
        // earlier bar must not stay up for a share the server stopped
        // stating.
        event.progress.isEmpty) {
      // A frame of another runtime session clears only its own key, never this
      // chat's call with the same Hermes id.
      toolProgress.clearFor(
        event.toolId,
        runtimeId: call == null || !sameRuntime
            ? event.runtimeId
            : call.runtimeId,
      );
      return;
    }
    toolProgress.update(call.id, event.progress, runtimeId: call.runtimeId);
  }

  void _updateReply(
    ChatThread thread,
    ChatMessage reply,
    void Function() edit,
  ) {
    if (!active) return;
    final epoch = _activityEpoch;
    final before = chatMessageToFlyer(reply);
    final wasPending = reply.isPending;
    final openBefore = _openRequestIds(reply);
    edit();
    if (wasPending && !reply.isPending) _workingSource.turnEnded(thread);
    notifyListeners();
    if (!_currentActivity(epoch)) return;
    syncMessage(
      controllerFor(thread),
      before,
      // A settled reply of a stored turn keeps the sources of the whole turn.
      chatMessageToFlyer(
        reply,
        sourceCalls: reply.isPending
            ? null
            : turnCallsEndedBy(thread.messages, reply),
      ),
    );
    if (onSurfaceChange == null) return;
    final trigger = wasPending && !reply.isPending
        ? SurfaceTrigger.reply
        : _openRequestIds(reply) != openBefore
        ? SurfaceTrigger.request
        : null;
    if (trigger == null) return;
    _touched[thread] = DateTime.now();
    _reportSurface(trigger);
  }
}

/// The reply a send opened for the turn Hermes ran on its own ahead of the
/// prompt. [last] stays after the turn ended, so a withdrawal of its requests
/// still finds it.
class _OwnTurn {
  ChatMessage? open;
  ChatMessage? last;

  /// Whether a frame that begins a turn has come: before that, an idle report
  /// is not the turn's end.
  var began = false;
}
