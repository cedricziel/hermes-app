part of 'chat_screen.dart';

/// The composer's draft, kept for the chat it was typed in across launches.
///
/// The screen still swaps drafts between chats in memory; this adds the
/// stored copy: what the user types is saved under the open chat, and a chat
/// opens with what it held before. Nothing here sends, queues or restores
/// into another chat.
extension _ChatScreenDrafts on _ChatScreenState {
  /// The composer changed. A programmatic set (a chat swap or a restore) is
  /// not an edit, and must not be written under whichever owner is current.
  void _draftTextChanged() {
    final autosave = _draftAutosave;
    if (autosave == null || _applyingDraft) return;
    _draftEdit++;
    autosave.changed(_draftScopeFor(_composerOwner), _composerController.text);
  }

  DraftScope? _draftScopeFor((String?, String?) owner) =>
      _draftPersistence?.scopeFor(owner.$2, owner.$1);

  /// Writes what the composer holds for the owner being left.
  void _flushDraft() {
    final autosave = _draftAutosave;
    if (autosave != null) unawaited(autosave.flush());
  }

  /// Sets the composer without treating it as typing.
  void _setComposerQuietly(TextEditingValue value) {
    _applyingDraft = true;
    try {
      _composerController.value = value;
    } finally {
      _applyingDraft = false;
    }
  }

  /// Reads the stored draft of [owner] once for this screen. While no scope is
  /// allowed (App Lock, a session that is not ready) it is not marked read, so
  /// unlocking tries again through the next change.
  void _restoreDraftFor((String?, String?) owner) {
    if (_draftPersistence == null || _draftRestored.contains(owner)) return;
    final scope = _draftScopeFor(owner);
    if (scope == null) return;
    _draftRestored.add(owner);
    final edit = _draftEdit;
    unawaited(_applyStoredDraft(owner, scope, edit));
  }

  Future<void> _applyStoredDraft(
    (String?, String?) owner,
    DraftScope scope,
    int edit,
  ) async {
    final text = await _draftPersistence?.read(scope);
    if (!mounted || text == null || text.isEmpty) return;
    // Nothing the user did meanwhile may be undone: not a chat switch, not a
    // keystroke, and not text the in-memory swap already put there.
    if (_composerOwner != owner || _draftEdit != edit) return;
    if (_composerController.text.isNotEmpty) return;
    final held = _drafts[owner];
    if (held != null && held.text.isNotEmpty) return;
    _setComposerQuietly(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
  }

  /// Forgets [owner]'s stored draft, after what the autosave already queued.
  void _forgetStoredDraft((String?, String?) owner) {
    final scope = _draftScopeFor(owner);
    if (scope == null) return;
    final autosave = _draftAutosave;
    if (autosave == null) {
      unawaited(_draftPersistence?.delete(scope));
    } else {
      unawaited(autosave.clear(scope));
    }
  }

  /// A deleted chat's draft, for the controller's own cleanup.
  Future<void> _deleteChatDraft(String threadId, String? profile) async {
    final persistence = _draftPersistence;
    if (persistence == null) return;
    final scope = persistence.scopeFor(threadId, profile);
    if (scope == null) return;
    final autosave = _draftAutosave;
    if (autosave == null) {
      await persistence.delete(scope);
    } else {
      await autosave.clear(scope);
    }
  }

  /// Sign-out, Change Server: what the composer held is not written now, and
  /// the next account starts with an empty box.
  void _dropStoredDrafts() {
    _draftAutosave?.cancel();
    _draftRestored.clear();
    _draftEdit++;
    _setComposerQuietly(TextEditingValue.empty);
  }
}
