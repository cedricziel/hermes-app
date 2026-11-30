/// One prompt the gateway has admitted to a live session: the gateway's own
/// queue entry, as `prompt.submit` and `prompt.receipt` report it.
///
/// Nothing here is stored or logged: an admission id names a turn on one
/// server, and the text belongs to the conversation.
library;

/// Where an admitted prompt stands, from `AdmissionStatus.status`.
enum AdmissionState {
  /// Admitted, waiting its turn in the session's FIFO.
  queued,

  /// Running now, or folded into the turn that was running.
  started,

  /// Lost across an owner restart: the app cannot tell whether it ran, and
  /// only `prompt.resolve_unknown` lets the FIFO behind it go on.
  unknown,

  /// Over. [PromptAdmission.outcome] says how.
  terminal,
}

/// An admission the gateway reported, with the fields the app acts on.
final class PromptAdmission {
  const PromptAdmission({
    required this.admissionId,
    required this.sequence,
    required this.state,
    this.outcome,
    this.executionGeneration,
    this.inputId,
  });

  /// The gateway's id for this admission, used by every control call.
  final String admissionId;

  /// Its place in the session's FIFO, lowest first.
  final int sequence;

  final AdmissionState state;

  /// How a terminal admission ended, such as `steered` or `cancelled`. A
  /// vocabulary the app does not know is kept as it came and read as "ended".
  final String? outcome;

  /// The execution that ran it; `prompt.resolve_unknown` needs it.
  final int? executionGeneration;

  /// The id the app sent for the prompt, which matches an admission in a
  /// snapshot to the send that made it. Never text.
  final String? inputId;

  bool get isQueued => state == AdmissionState.queued;
  bool get isUnknown => state == AdmissionState.unknown;
  bool get isTerminal => state == AdmissionState.terminal;

  /// Whether the gateway folded this prompt into a turn that was already
  /// running, so no reply of its own follows.
  bool get foldedIntoRunningTurn =>
      isTerminal && (outcome == 'steered' || outcome == 'redirected');

  /// Reads an `AdmissionStatus`, or null when the answer is not one: no id,
  /// no sequence, or a status this app cannot act on. Lenient by design, so a
  /// newer gateway's extra fields or statuses never break a send.
  static PromptAdmission? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['admission_id'];
    final sequence = json['sequence'];
    final state = switch (json['status']) {
      'queued' => AdmissionState.queued,
      'started' => AdmissionState.started,
      'unknown' => AdmissionState.unknown,
      'terminal' => AdmissionState.terminal,
      _ => null,
    };
    if (id is! String || id.isEmpty || sequence is! int || state == null) {
      return null;
    }
    final outcome = json['outcome'];
    final generation = json['execution_generation'];
    final inputId = json['input_id'];
    return PromptAdmission(
      admissionId: id,
      sequence: sequence,
      state: state,
      outcome: outcome is String && outcome.isNotEmpty ? outcome : null,
      executionGeneration: generation is int ? generation : null,
      inputId: inputId is String && inputId.isNotEmpty ? inputId : null,
    );
  }

  /// The `pending` admissions of a session snapshot, in FIFO order. Rows that
  /// are not admissions are skipped, as every other lenient parse in the app.
  static List<PromptAdmission> pendingFrom(Object? json) {
    if (json is! List) return const [];
    final rows = <PromptAdmission>[];
    for (final row in json) {
      if (row is! Map) continue;
      final admission = fromJson(row);
      if (admission != null) rows.add(admission);
    }
    rows.sort((a, b) => a.sequence.compareTo(b.sequence));
    return List.unmodifiable(rows);
  }

  @override
  String toString() =>
      'PromptAdmission(sequence: $sequence, state: ${state.name})';
}
