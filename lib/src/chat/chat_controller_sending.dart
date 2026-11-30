part of 'chat_controller.dart';

/// Prompt submission and the lifetime of its initial reply stream.
extension _ChatControllerSending on ChatController {
  bool _send(
    ChatThread? selected,
    String typed,
    List<SharedFile> files, {
    String? displayText,
    bool queued = false,
    List<ChatAttachment>? readyAttachments,
    List<OutgoingAttachment>? readyOutgoing,
    _ProtectedQueuedSend? protectedSend,
    _VoiceTurn? voice,
  }) {
    if (protectedSend != null &&
        (selected == null || !_bound.contains(selected))) {
      return false;
    }
    if (_sessionStates[selected]?.reclaimedReason != null) return false;
    if (!active ||
        _moveHolds(selected) ||
        _ChatControllerCheckpoints(this)._actionHolds(selected)) {
      return false;
    }
    final epoch = _activityEpoch;
    final undo = _SendUndo(
      title: selected?.title ?? _newChatTitle,
      prior: selected == null ? null : _sentPrompts[selected],
      updatedAt: selected?.updatedAt,
      generation: selected == null ? null : _generations[selected],
      settledReply: selected == null ? null : _settledReply(selected),
      settled: selected != null && _queueSettled.contains(selected),
      bound: selected != null && _bound.contains(selected),
    );
    final sizes = readyAttachments == null ? _sizesOrExplain(files) : <int>[];
    if (sizes == null) return false;
    final attachments = <ChatAttachment>[...?readyAttachments];
    final outgoing = <OutgoingAttachment>[...?readyOutgoing];
    for (final (i, file) in files.indexed) {
      final kind = file.isImage ? AttachmentKind.image : AttachmentKind.file;
      attachments.add(
        ChatAttachment(
          name: file.name,
          kind: kind,
          path: file.path,
          size: sizes[i],
        ),
      );
      outgoing.add(
        OutgoingAttachment(
          name: file.name,
          kind: kind,
          mimeType: file.mimeType,
          read: File(file.path).readAsBytes,
        ),
      );
    }

    final label = typed.isEmpty
        ? (readyAttachments?.firstOrNull?.name ?? files.first.name)
        : displayText ?? typed;
    final thread =
        selected ??
        ChatThread(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          title: label,
          updatedAt: DateTime.now(),
          modelChoice: _newChatModel,
        );
    if (selected == null) {
      _carryPendingChoice(thread);
      _threads.insert(0, thread);
      _selectedId = thread.id;
    }
    // A chat that has a name keeps it, even when its messages are not loaded
    // or a retry or an edit emptied them; only a chat with none gets a title
    // made from the prompt, which is not a name.
    // A stored chat whose first page is not read yet has no messages here
    // either, so its emptiness says nothing.
    final unread =
        _unloaded.contains(thread.id) ||
        _loadingMessages.containsKey(thread.id);
    if (protectedSend == null &&
        thread.messages.isEmpty &&
        !thread.named &&
        !unread) {
      thread
        ..title = label.length > 48 ? '${label.substring(0, 48)}…' : label
        ..named = false;
    }
    if (protectedSend == null && !thread.named) {
      undo.appliedTitle = thread.title;
    }

    final threadId = _bound.contains(thread) ? thread.id : null;
    final userMessage = ChatMessage(
      id: _newMessageId(thread),
      role: ChatRole.user,
      content: displayText ?? typed,
      submittedText: displayText == null ? null : typed,
      createdAt: DateTime.now(),
      attachments: attachments,
    );
    _sentPrompts[thread] = userMessage;
    if (protectedSend == null) {
      thread.messages.add(userMessage);
      for (final flyer in chatMessageToFlyer(userMessage)) {
        controllerFor(thread).insertMessage(flyer);
      }
    }
    // A reply of its own: no stop asked before it is about it, and the answer
    // to one is no longer about this thread's current reply.
    _holds.remove(thread);
    _interrupts.remove(thread);
    _generations[thread] = ++_generationSeq;
    undo.bumped = _generations[thread];
    final placeholder = _addPlaceholder(thread)
      ..regenerated = _regenerating.remove(thread);
    undo.regenerated = placeholder.regenerated;
    thread.updatedAt = undo.stamped = DateTime.now();
    notifyListeners();
    if (!_currentActivity(epoch)) return false;
    final transport = this.transport;
    if (transport == null) {
      Future.delayed(const Duration(milliseconds: 900), () {
        if (!_currentActivity(epoch)) return;
        _updateReply(thread, placeholder, () {
          placeholder.status = MessageStatus.sent;
          placeholder.content = buildMockReply(label);
        });
        _drainQueue(thread);
      });
    } else {
      _streamReply(
        transport,
        thread,
        placeholder,
        typed,
        outgoing,
        threadId,
        queued: queued,
        submittedUser: userMessage,
        protectedSend: protectedSend,
        deferredUser: protectedSend == null ? null : userMessage,
        voice: voice,
        undo: undo,
      );
      if (!_currentActivity(epoch)) return false;
      unawaited(_attention.askForPermission());
    }
    return true;
  }

  /// Appends the assistant message a reply that is about to stream fills in.
  ChatMessage _addPlaceholder(ChatThread thread) {
    _queueTurnReady.remove(thread);
    _queueSettled.remove(thread);
    // A new turn starts: a completion that comes now is its, not the reply
    // settled before it.
    for (final message in thread.messages.reversed) {
      if (message.role != ChatRole.assistant) continue;
      message.settledWithoutCompletion = false;
      message.lateCompletionExpected = false;
      break;
    }
    // The queue waited for the session to settle after the turn before. This
    // one decides when it may go on.
    _settleTimers.remove(thread)?.cancel();
    return _insertReply(thread);
  }

  /// Adds a thinking assistant message to [thread], at the end or, with
  /// [before], in front of that message.
  ChatMessage _insertReply(ChatThread thread, {ChatMessage? before}) {
    final reply = ChatMessage(
      id: _newMessageId(thread),
      role: ChatRole.assistant,
      content: '',
      createdAt: before?.createdAt ?? DateTime.now(),
      status: MessageStatus.thinking,
    );
    final at = before == null ? -1 : thread.messages.indexOf(before);
    if (at < 0) {
      thread.messages.add(reply);
    } else {
      thread.messages.insert(at, reply);
    }
    final chat = controllerFor(thread);
    final slot = at < 0
        ? -1
        : chat.messages.indexWhere(
            (m) => m.id == chatMessageToFlyer(before!).firstOrNull?.id,
          );
    for (final (i, flyer) in chatMessageToFlyer(reply).indexed) {
      chat.insertMessage(flyer, index: slot < 0 ? null : slot + i);
    }
    return reply;
  }

  /// The size of each of [files], or null after telling the user which one
  /// cannot be sent. The composer keeps its text and attachments then.
  List<int>? _sizesOrExplain(List<SharedFile> files) {
    final sizes = <int>[];
    for (final file in files) {
      final int size;
      try {
        size = File(file.path).lengthSync();
      } on FileSystemException {
        report(attachmentFailedMessage(file.name, kAttachmentUnreadable));
        return null;
      }
      if (size > kMaxAttachmentBytes) {
        report(attachmentTooLargeMessage(file.name));
        return null;
      }
      sizes.add(size);
    }
    return sizes;
  }

  void _streamReply(
    ChatTransport transport,
    ChatThread thread,
    ChatMessage reply,
    String text,
    List<OutgoingAttachment> attachments,
    String? threadId, {
    bool queued = false,
    required ChatMessage submittedUser,
    _ProtectedQueuedSend? protectedSend,
    ChatMessage? deferredUser,
    _VoiceTurn? voice,
    required _SendUndo undo,
  }) {
    _beginMoaTurn(thread, reply);
    final epoch = _activityEpoch;
    final queueGeneration = _loadGeneration;
    final run = _diag.begin(thread);
    late final StreamSubscription<ChatEvent> subscription;
    final profile = _profile;
    // A new turn: what a run announced of an earlier one says nothing of it.
    unawaited(runningReplies?.takeAnnounced(profile, thread.id));
    _rememberedSince.remove((profile, thread.id));
    var failed = false;
    var stopped = false;
    var stoppedIdle = false;
    var folded = false;
    var settled = false;
    // Set once the turn is the server's: its prompt was accepted or a frame of
    // its reply came. A connection lost before that says nothing of a turn.
    var begun = false;
    // Set when a spoken turn left no trace: it was withdrawn before it was
    // written, or Hermes took it as a stop phrase. Fixed words, for telemetry.
    String? withdrawn;
    final own = _OwnTurn();
    // The connection dropped under a turn the server has: it may still run, so
    // the reply waits for it instead of failing (see [markReconnecting]).
    bool lost(Object? error) =>
        withdrawn == null &&
        !folded &&
        reply.isPending &&
        isConnectionLost(error) &&
        // Only what this send itself saw: the transport's acceptance flag
        // belongs to its latest send, which may be another chat's.
        (begun || error is SendFailure || error is GatewayReplyLost);
    String outcome(Object? error) {
      if (withdrawn != null) return withdrawn!;
      if (lost(error)) return 'reconnecting';
      if (error != null || reply.isPending && !folded) return 'failed';
      if (folded) return 'folded';
      if (stopped) return 'stopped';
      return failed || reply.status == MessageStatus.error
          ? 'failed'
          : 'completed';
    }

    // Ends this send from outside, with an error, once the controller decided
    // the reply is over: no later frame of it may touch the reply again.
    late final void Function(Object) finish;

    void end([Object? error]) {
      if (!_currentActivity(epoch)) return;
      if (_sendEnds[thread] case final ends?) {
        ends.remove(finish);
        if (ends.isEmpty) _sendEnds.remove(thread);
      }
      // A turn that may still run keeps its mixture-of-agents card and its
      // warnings: nothing of it ended.
      final holding = lost(error);
      if (!holding) _finishMoaTurn(thread, reply);
      if (!_bound.contains(thread)) _finishQueueBinding(thread, false);
      if (protectedSend != null && !protectedSend.accepted) {
        if (!protectedSend.restored && protectedSend.started) {
          _replaceQueueState(
            thread,
            protectedSend,
            QueueRecordState.submissionStarted,
          );
          _restoredQueues.add(thread);
        } else if (!protectedSend.provenNotSubmitted) {
          _replaceQueueState(thread, protectedSend, QueueRecordState.queued);
        }
      }
      _replies.remove(subscription);
      if (!holding && (error != null || (!folded && reply.isPending))) {
        _discardWarnings(thread);
      }
      _sending.update(thread, (n) => n - 1);
      if (_sending[thread] == 0) _sending.remove(thread);
      final endedAs = outcome(error);
      breadcrumbs('chat.reply.ended', {'outcome': endedAs});
      final queuedBehind = _queues[thread]?.length ?? 0;
      if (holding) _diag.hold(thread, run);
      _diag.ended(
        thread,
        run,
        outcome: withdrawn != null
            ? 'withdrawn'
            : endedAs == 'reconnecting'
            ? 'lost_connection'
            : endedAs == 'completed' && stoppedIdle
            ? 'stopped'
            : endedAs,
        error: error,
        stopped: stopped || (stoppedIdle && endedAs == 'completed'),
        queued: queuedBehind,
        serverReportedFailure: failed || reply.status == MessageStatus.error,
      );
      if (holding && queuedBehind > 0) {
        _diag.queue(thread, 'held', queuedBehind);
      }
      _closeOwnTurn(
        thread,
        own,
        profile,
        failed: error != null,
        announceFailure: !reply.isPending,
      );
      if (!_currentActivity(epoch)) return;
      if (withdrawn != null) {
        _abandon(thread);
        // Nothing ran, so the queue (a typed prompt may have joined it while
        // this turn was being opened) goes on as after any turn that ended.
        if (_turnEnded(thread)) {
          _drainQueue(thread);
        }
        // Opening the session closed the watch that listened between turns:
        // listen again, as after a send that ended any other way.
        if (_bound.contains(thread)) {
          _followUps(transport, thread, profile);
          if (!_currentActivity(epoch)) return;
          _refetchIfIdle(thread);
        }
        notifyListeners();
      } else if (folded) {
        // The prompt went into the turn already running, whose events follow
        // on the thread's follow-ups.
        if (error == null) {
          _followUps(transport, thread, profile);
          if (!_currentActivity(epoch)) return;
          // A stop of the running turn in flight decides when the queue goes
          // on: its answer, or the end of that turn.
          if (_holdOf(thread) == _Hold.none) _awaitSettle(thread);
          unawaited(refreshActive());
        } else {
          _turnEnded(thread, halted: true);
          // No notification: the prompt's reply was folded away, so none is
          // pending to announce.
          _announce(
            thread,
            const ReplyCompleted('', failed: true),
            profile,
            notify: false,
          );
          notifyListeners();
        }
      } else if (lost(error)) {
        // Nothing is marked failed, announced or released: the turn is still
        // the server's, and the queue waits behind it as it did.
        _holdForReconnect(thread, reply);
      } else if (reply.isPending) {
        // The queue rule after any failed reply: halted, so what waits in it
        // stays and nothing is sent by itself.
        _turnEnded(thread, halted: true);
        final loss = replyLossOf(error);
        if (loss != null) {
          breadcrumbs('chat.reply.settled', {'reason': loss.name});
        }
        _updateReply(
          thread,
          reply,
          () =>
              loss == null ? failReply(reply, error) : settleLost(reply, loss),
        );
        _forgetSettledProgress(reply);
        if (!_currentActivity(epoch)) return;
        _announce(thread, const ReplyCompleted('', failed: true), profile);
        // A reply the server lost may still be picked up and read again: what
        // it did meanwhile goes into this same bubble.
        if (loss != null) _afterLossSettle(thread, transport, profile);
        // Whether the server still runs the turn decides if Retry and Edit
        // come back.
        if (reply.serverMayRun) unawaited(refreshActive());
        // A send that gave up asks for the thread to be read again: what
        // Hermes ran meanwhile is in its history. The read keeps this failed
        // turn after it (see [refreshThread]).
        _refetchIfIdle(thread);
      } else if (error == null) {
        // The watch is parked whatever ended the reply, so the follow-ups
        // listen to it. Only a reply that ended well drains the queue; after a
        // failure or a stop it stays paused for the user.
        final halted = failed || stopped || reply.status == MessageStatus.error;
        final drain = _turnEnded(
          thread,
          halted: halted,
          idleOnly: reply.settledWithoutCompletion,
        );
        _followUps(transport, thread, profile);
        if (!_currentActivity(epoch)) return;
        if (drain) {
          if (settled) {
            _drainQueue(thread);
          } else {
            _awaitSettle(thread);
          }
        }
        _refetchIfIdle(thread);
        unawaited(refreshActive());
        if (!drain) notifyListeners();
      } else {
        // The queue is left paused; the screen shows it.
        _turnEnded(thread, halted: true);
        notifyListeners();
      }
    }

    finish = (Object error) {
      if (!_replies.contains(subscription)) return;
      unawaited(subscription.cancel());
      end(error);
    };
    _sending.update(thread, (n) => n + 1, ifAbsent: () => 1);
    liveActivities?.begin(thread, profile: profile);
    _announcedTurns.add(thread);
    _watchSource?.begin(
      thread,
      title: _watchTitle(thread),
      threadId: _watchThreadId(thread, profile),
    );
    if (!_currentActivity(epoch)) return;
    breadcrumbs('chat.reply.started', {
      'queued': queued,
      'attachments': attachments.length,
    });
    final Stream<ChatEvent> stream;
    if (protectedSend == null) {
      stream = transport.send(
        threadId: threadId,
        profile: profile,
        text: text,
        attachments: attachments,
        model: thread.modelChoice,
        queued: queued,
        workspace: _choiceForSend(thread, threadId),
        voiceTurn: voice != null,
        interrupted: voice?.interrupted ?? false,
        authorize: voice?.wanted,
        onSubmitting: voice?.onSubmitting,
      );
    } else {
      stream = (transport as QueueSubmissionTransport).sendQueued(
        threadId: threadId,
        profile: profile,
        text: text,
        attachments: attachments,
        model: thread.modelChoice,
        queueDispatchAllowed: () =>
            queueAvailable(thread) &&
            _queueContextCurrent(
              thread,
              protectedSend,
              profile,
              queueGeneration,
            ) &&
            _entryFor(thread, protectedSend) != null,
        beforeSubmit: () async {
          if (!queueAvailable(thread) ||
              !_queueContextCurrent(
                thread,
                protectedSend,
                profile,
                queueGeneration,
              ) ||
              _entryFor(thread, protectedSend) == null) {
            throw QueueSubmissionNotStarted(
              StateError('Queue scope unavailable'),
            );
          }
          await protectedSend.store.beginSubmission(
            protectedSend.scope,
            protectedSend.id,
            protectedSend.claim,
          );
          protectedSend.started = true;
          _replaceQueueState(
            thread,
            protectedSend,
            QueueRecordState.submissionStarted,
            submitting: true,
          );
          if (!queueAvailable(thread) ||
              !_queueContextCurrent(
                thread,
                protectedSend,
                profile,
                queueGeneration,
              )) {
            throw QueueSubmissionNotStarted(
              StateError('Queue scope unavailable'),
            );
          }
        },
        onNotSubmitted: () => _restoreNotSubmitted(thread, protectedSend),
      );
    }
    subscription = stream.listen(
      (event) {
        if (!_currentActivity(epoch)) return;
        if (event is PromptAcknowledged ||
            event is PromptAccepted &&
                PromptAccepted.allowedStatuses.contains(event.status) ||
            beginsTurn(event)) {
          begun = true;
        }
        if (event is PromptAcknowledged) {
          if (protectedSend == null ||
              _queueContextCurrent(
                thread,
                protectedSend,
                profile,
                queueGeneration,
              )) {
            _assignPromptReceipt(
              thread,
              submittedUser,
              event,
              profile,
              inserted: protectedSend == null,
            );
          }
          return;
        }
        if (event is PromptAccepted &&
            event.status == PromptAccepted.voiceStopped) {
          // Hermes took the words as a stop phrase, typed or spoken: no turn
          // runs, so neither the prompt nor its placeholder is shown.
          withdrawn = 'voice_stopped';
          // A durable queued prompt Hermes consumed is settled, not failed.
          if (protectedSend != null) _acceptedQueue(thread, protectedSend);
          voice?.answer(VoiceTurnAnswer.voiceStopped);
          _dropUnsentTurn(thread, submittedUser, reply, undo);
          // A typed prompt has no call turn to hear it: tell the calls.
          if (voice == null) {
            for (final listener in [..._voiceStoppedListeners]) {
              listener(thread);
            }
            _stopCommandTyped(thread, text);
          }
          return;
        }
        if (voice != null && event is PromptAccepted) {
          voice.answer(switch (event.status) {
            'queued' => VoiceTurnAnswer.queued,
            'steered' => VoiceTurnAnswer.steered,
            'redirected' => VoiceTurnAnswer.redirected,
            _ => VoiceTurnAnswer.started,
          });
          return;
        }
        if (event is PromptAccepted &&
            protectedSend != null &&
            PromptAccepted.allowedStatuses.contains(event.status)) {
          if (deferredUser != null &&
              _queueContextCurrent(
                thread,
                protectedSend,
                profile,
                queueGeneration,
              )) {
            final index = thread.messages.indexOf(reply);
            thread.messages.insert(
              index < 0 ? thread.messages.length : index,
              deferredUser,
            );
            _reactionHistory(thread);
            if (!_queueContextCurrent(
              thread,
              protectedSend,
              profile,
              queueGeneration,
            )) {
              _acceptedQueue(thread, protectedSend);
              return;
            }
            final controller = controllerFor(thread);
            final flyerIndex = controller.messages.indexWhere(
              (item) => item.id == chatMessageToFlyer(reply).firstOrNull?.id,
            );
            for (final flyer in chatMessageToFlyer(deferredUser)) {
              controller.insertMessage(
                flyer,
                index: flyerIndex < 0 ? null : flyerIndex,
              );
            }
            _dropStoredCopy(thread, deferredUser);
          }
          _acceptedQueue(thread, protectedSend);
          return;
        }
        if (event is ReplyCompleted) {
          failed = event.failed;
          stopped = event.stopped;
        }
        if (event is PromptFolded) folded = true;
        if (event is SessionInfo && event.running == false) {
          settled = true;
          // For telemetry only: an idle report that ends a turn the user
          // stopped is a stop, not a completion.
          stoppedIdle = switch (_holdOf(thread)) {
            _Hold.stopping || _Hold.paused => true,
            _ => stoppedIdle,
          };
        }
        if (event is UnsolicitedEvent) {
          _onOwnTurnEvent(thread, reply, own, event.event, profile);
          return;
        }
        _onReplyEvent(thread, reply, event, profile);
      },
      onError: (Object error) {
        if (voice != null && error is PromptNotSent) {
          if (!_currentActivity(epoch)) return;
          withdrawn = 'not_sent';
          voice.answer(VoiceTurnAnswer.withdrawn);
          _dropUnsentTurn(thread, submittedUser, reply, undo);
        }
        end(error);
      },
      onDone: end,
      cancelOnError: true,
    );
    _replies.add(subscription);
    (_sendEnds[thread] ??= []).add(finish);
  }
}
