import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:hermes_api/hermes_api.dart';
import 'package:uuid/uuid.dart';

import '../agent_messages/agent_delivery.dart';
import '../api/request_timeout.dart';
import '../api/uninitialized_store.dart';
import '../voice/calls/call_config.dart';
import '../voice/voice_support.dart';
import '../voice/synthesized_speech.dart';
import 'chat_models.dart';
import 'reactions/reaction_state.dart';
import 'report_chat_bug.dart';
import 'thread_sections.dart';
import 'stored_content.dart';
import 'tool_result.dart';

/// One page of the session list. Ask for the next one at [nextOffset] while
/// [hasMore].
class ThreadPage {
  const ThreadPage({
    required this.threads,
    required this.nextOffset,
    required this.hasMore,
  });

  final List<ChatThread> threads;
  final int nextOffset;
  final bool hasMore;
}

/// One page of a session's transcript, counted back from its newest row. Ask
/// for the next, older one with an offset of the [rows] read so far while
/// [hasMore].
class MessagePage {
  const MessagePage({
    required this.messages,
    required this.rows,
    required this.hasMore,
  });

  final List<ChatMessage> messages;

  /// Server rows this page added, without the ones it read again.
  final int rows;
  final bool hasMore;
}

/// Loads chat threads and their messages from the Hermes dashboard through
/// the generated [DefaultApi].
///
/// The spec declares no response schemas for the session routes, so the
/// generated methods return untyped JSON; the row shapes parsed here follow
/// what the dashboard serialises (`sessions` / `messages` envelopes, epoch
/// seconds for timestamps, OpenAI-style `tool_calls`). Rows that don't fit
/// are skipped rather than failing the whole list.
class HermesChatRepository {
  HermesChatRepository(this._api);

  final DefaultApi _api;

  /// Most recently active sessions first. Threads come back without
  /// messages; fetch them with [loadMessages] when a thread is opened.
  ///
  /// Each profile keeps its sessions in its own database, so a session id is
  /// only unique within one. Without [profile] the dashboard answers for the
  /// profile it is scoped to, whatever the sticky active profile is.
  Future<List<ChatThread>> loadThreads({
    int limit = 50,
    String? profile,
  }) async => (await loadThreadPage(limit: limit, profile: profile)).threads;

  /// One page of the session list, archived sessions left out. The dashboard
  /// appends every pinned session it did not otherwise reach to each page, so
  /// pages can repeat rows; callers de-duplicate by id.
  Future<ThreadPage> loadThreadPage({
    int limit = 50,
    int offset = 0,
    String? profile,
  }) async {
    final Response<Object> response;
    try {
      response = await _api.getSessionsApiSessionsGet(
        limit: limit,
        offset: offset,
        order: 'recent',
        archived: 'exclude',
        profile: profile,
      );
    } on DioException catch (error) {
      // A profile whose state.db Hermes has not initialized yet (its gateway
      // has never run) holds no chats, and the server says so with a 503.
      // That is an empty list, not a failed one; any other 503 still surfaces.
      if (isUninitializedStore(error)) {
        return ThreadPage(
          threads: const [],
          nextOffset: offset + limit,
          hasMore: false,
        );
      }
      rethrow;
    }
    final rows = _rows(response.data, 'sessions');
    final total = switch (response.data) {
      {'total': final int total} => total,
      _ => null,
    };
    return ThreadPage(
      threads: [for (final row in rows) ?_thread(row)],
      nextOffset: offset + limit,
      hasMore: total == null ? rows.length >= limit : offset + limit < total,
    );
  }

  /// One page of the chats [profile]'s messenger deliveries created, newest
  /// first.
  Future<DeliveryPage> loadDeliveries({
    String? profile,
    int offset = 0,
    CancelToken? cancelToken,
  }) async {
    final response = await _api.getSessionsApiSessionsGet(
      limit: kDeliveryPageSize,
      offset: offset,
      order: 'created',
      archived: 'exclude',
      source_: kDeliverySource,
      profile: profile,
      cancelToken: cancelToken,
    );
    final rows = _rows(response.data, 'sessions');
    final total = switch (response.data) {
      {'total': final int total} => total,
      _ => null,
    };
    // The window is the first rows; pinned ones not in it follow. `total`
    // also counts hidden sessions, so it can overstate what follows; the
    // page limit bounds the cost.
    final window = rows.take(kDeliveryPageSize);
    final full =
        rows.length >= kDeliveryPageSize &&
        (total == null || offset + kDeliveryPageSize < total);
    final oldest = full ? rows[kDeliveryPageSize - 1]['started_at'] : null;
    return DeliveryPage(
      [for (final row in rows) ?AgentDelivery.fromRow(row)],
      full: full,
      oldestStartedAt: oldest is num ? oldest.toDouble() : null,
      listed: [
        for (final row in window)
          if (row['archived'] != true)
            if (row['started_at'] case final num startedAt)
              startedAt.toDouble(),
      ],
    );
  }

  /// One session by id, or null when the dashboard does not have it. For a
  /// session outside the pages [loadThreadPage] has read, such as an old run
  /// of a scheduled task. [profile] must be the one the session lives under.
  Future<ChatThread?> loadThread(String id, {String? profile}) async {
    try {
      final response = await _api.getSessionDetailApiSessionsSessionIdGet(
        sessionId: id,
        profile: profile,
      );
      final data = response.data;
      return data is Map<String, dynamic> ? _thread(data) : null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  /// The id of the latest chat in [id]'s compression chain, which is [id]
  /// itself when it never compressed, or null when the dashboard says the
  /// session is gone (404 `Session not found`). Any other failure, a 404 of a
  /// server without the route included, is thrown. A read, sent once.
  Future<String?> latestDescendant(String id, {String? profile}) async {
    try {
      final response = await _api
          .getSessionLatestDescendantApiSessionsSessionIdLatestDescendantGet(
            sessionId: id,
            profile: profile,
          );
      return switch (response.data) {
        {'session_id': final String tip} when tip.isNotEmpty => tip,
        _ => throw const FormatException('latest-descendant without an id'),
      };
    } on DioException catch (e) {
      final body = e.response?.data;
      if (e.response?.statusCode == 404 &&
          body is Map &&
          body['detail'] == 'Session not found') {
        return null;
      }
      rethrow;
    }
  }

  /// The chats of [profile] whose id or messages match [query], best first.
  /// A blank query finds nothing and sends nothing.
  Future<List<ThreadSearchHit>> searchThreads(
    String query, {
    String? profile,
    int limit = 20,
  }) async {
    if (query.trim().isEmpty) return const [];
    final response = await _api.searchSessionsApiSessionsSearchGet(
      q: query,
      limit: limit,
      profile: profile,
    );
    return [
      for (final row in _rows(response.data, 'results')) ?_hit(row, profile),
    ];
  }

  static ThreadSearchHit? _hit(Map<String, dynamic> row, String? profile) {
    final id = switch (row) {
      {'id': final String id} when id.isNotEmpty => id,
      {'session_id': final String id} when id.isNotEmpty => id,
      _ => null,
    };
    if (id == null) return null;
    return ThreadSearchHit(
      id: id,
      title: _title(row),
      snippet: _snippet(row['snippet']),
      updatedAt: _time(row['last_active'] ?? row['session_started']),
      profile: profile,
    );
  }

  static final _matchMarker = RegExp('>>>|<<<');

  /// FTS5 wraps each match in `>>>` and `<<<`.
  static List<SnippetPart> _snippet(Object? raw) {
    if (raw is! String) return const [];
    final parts = <SnippetPart>[];
    for (final (i, piece) in raw.split(_matchMarker).indexed) {
      final text = piece.replaceAll('\n', ' ');
      if (text.isNotEmpty) parts.add((text: text, match: i.isOdd));
    }
    return parts;
  }

  /// How long transcribing [clipBytes] of audio may take: at least three
  /// minutes, and longer for a long recording, as Hermes' desktop allows
  /// (0.1 ms per character of the base64 upload).
  static Duration transcribeTimeout(int clipBytes) => Duration(
    milliseconds: (clipBytes * 4 / 3 * 0.1).round().clamp(180000, 600000),
  );

  /// What the dashboard's speech-to-text heard in [audio], empty when it
  /// heard no speech. A long recording can take longer to transcribe than a
  /// request normally waits; [timeout] allows for that.
  Future<String> transcribe(
    Uint8List audio, {
    required String mimeType,
    String? profile,
    Duration? timeout,
  }) async {
    final response = await _api.transcribeAudioUploadApiAudioTranscribePost(
      audioTranscriptionRequest: AudioTranscriptionRequest(
        dataUrl: 'data:$mimeType;base64,${base64Encode(audio)}',
        mimeType: mimeType,
      ),
      profile: profile,
      extra: timeout == null ? null : receiveTimeoutExtra(timeout),
    );
    return switch (response.data) {
      {'transcript': final String transcript} => transcript.trim(),
      _ => '',
    };
  }

  /// What voice input [profile]'s speech providers allow, or
  /// [VoiceSupport.none] when the dashboard cannot say (an older one has no
  /// voice routes).
  Future<VoiceSupport> voiceSupport({String? profile}) async {
    try {
      return await voiceConfiguration(profile: profile);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'the voice support');
      return VoiceSupport.none;
    }
  }

  /// Whether the profile's voice chat mode is GPT-Live
  /// (`GET /api/audio/voice-live/status`, `mode: gpt-live`). Non-secret.
  Future<bool> voiceLiveIsGptLive({String? profile}) async {
    final response = await _api.getVoiceLiveStatusApiAudioVoiceLiveStatusGet(
      profile: profile,
    );
    final body = response.data;
    return body is Map && body['mode'] == 'gpt-live';
  }

  /// The profile's own `voice` keys (defaults left out), for one call.
  Future<VoiceCallConfig> voiceCallConfig({String? profile}) async {
    final response = await _api.getConfigApiConfigGet(
      profile: profile,
      includeDefaults: false,
    );
    return VoiceCallConfig.fromJson(response.data);
  }

  /// Explicit speak-stream fallback, on the same authenticated API/profile.
  Future<SynthesizedSpeech> synthesize(
    String text, {
    String? profile,
    required CancelToken cancellation,
  }) async {
    final response = await _api.speakTextApiAudioSpeakPost(
      tTSSpeakRequest: TTSSpeakRequest(text: text),
      profile: profile,
      cancelToken: cancellation,
      extra: receiveTimeoutExtra(const Duration(seconds: 90)),
    );
    return SynthesizedSpeech.fromJson(response.data);
  }

  /// Strict variant for readiness checks, which distinguish old servers from
  /// connection/auth failures. Only non-secret capability flags are retained.
  Future<VoiceSupport> voiceConfiguration({String? profile}) async {
    final response = await _api.getClientVoiceConfigApiAudioVoiceConfigGet(
      profile: profile,
    );
    return VoiceSupport.fromJson(response.data);
  }

  /// Asks the dashboard to load (or lets it unload) the profile's
  /// speech-to-text model ahead of a recording, under the name [lease].
  Future<void> holdSpeechToText(
    String lease, {
    required bool active,
    String? profile,
  }) => _api.sttLeaseApiAudioSttLeasePost(
    sTTLeaseRequest: STTLeaseRequest(lease: lease, active: active),
    profile: profile,
  );

  /// Asks the dashboard to warm (or let go of) the profile's text-to-speech
  /// provider for a call, under the name [lease].
  Future<void> holdTextToSpeech(
    String lease, {
    required bool active,
    String? profile,
  }) => _api.ttsLeaseApiAudioTtsLeasePost(
    tTSLeaseRequest: TTSLeaseRequest(lease: lease, active: active),
    profile: profile,
  );

  static String? _stored(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    return value;
  }

  static ChatThread? _thread(Map<String, dynamic> row) {
    final id = row['id'];
    if (id is! String || id.isEmpty) return null;
    return ChatThread(
      id: id,
      title: _title(row),
      updatedAt: _time(row['last_active'] ?? row['started_at']),
      pinned: row['pinned'] == true,
      folderPath: sessionFolderPath(row),
      workingDirectory: _stored(row['cwd']),
      branch: _stored(row['git_branch']),
      // Only `_branched_from` marks a branch: `parent_session_id` is also a
      // compression continuation or a sub-agent, and a reset is no branch.
      branchParentId: _stored(row['_reset_from']) == null
          ? _stored(row['_branched_from'])
          : null,
      remote: true,
      named:
          row['title'] is String && (row['title'] as String).trim().isNotEmpty,
      unread: _unread(row),
      runtimeRevision: switch (row['runtime_revision']) {
        final int revision => revision,
        _ => null,
      },
      runtimeGeneration: switch (row['runtime_generation']) {
        final int generation => generation,
        _ => null,
      },
    );
  }

  /// List rows say `unread`. A single session only has the `last_read_at`
  /// watermark it is computed from (null: never tracked, which counts as
  /// read; 0: marked unread) and its stored `last_activity_at`.
  static bool _unread(Map<String, dynamic> row) {
    if (row['unread'] case final bool unread) return unread;
    final lastRead = row['last_read_at'];
    if (lastRead is! num) return false;
    final activity = [
      row['last_active'],
      row['last_activity_at'],
      row['started_at'],
    ].whereType<num>().fold<num>(0, max);
    return activity > lastRead;
  }

  /// The session-changing calls take the [profile] the session was listed
  /// under, like [loadMessages], and the chat's [revision]/[generation] when
  /// the caller has them: since Hermes 0.23 a mutation must name the row it
  /// was written against, and is refused otherwise.
  ///
  /// Sets the title and returns the one the dashboard stored (an empty title
  /// clears it) with the counters its answer left for the next mutation.
  Future<({String title, SessionMutation written})> renameThread(
    String id,
    String title, {
    String? profile,
    int? revision,
    int? generation,
  }) async {
    final response = await _patch(
      id,
      profile: profile,
      title: title,
      revision: revision,
      generation: generation,
    );
    return (
      title: switch (response.data) {
        {'title': final String stored} => stored,
        _ => title,
      },
      written: _written(response.data),
    );
  }

  Future<SessionMutation> setPinned(
    String id,
    bool pinned, {
    String? profile,
    int? revision,
    int? generation,
  }) async => _written(
    (await _patch(
      id,
      profile: profile,
      pinned: pinned,
      revision: revision,
      generation: generation,
    )).data,
  );

  Future<SessionMutation> archiveThread(
    String id, {
    String? profile,
    int? revision,
    int? generation,
  }) async => _written(
    (await _patch(
      id,
      profile: profile,
      archived: true,
      revision: revision,
      generation: generation,
    )).data,
  );

  Future<SessionMutation> markRead(
    String id, {
    String? profile,
    int? revision,
    int? generation,
  }) async => _written(
    (await _patch(
      id,
      profile: profile,
      unread: false,
      revision: revision,
      generation: generation,
    )).data,
  );

  /// Deleting a session the dashboard no longer has counts as success.
  Future<void> deleteThread(
    String id, {
    String? profile,
    int? revision,
    int? generation,
  }) => _fenced(
    id,
    profile,
    revision,
    generation,
    (fence) => _api.deleteSessionEndpointApiSessionsSessionIdDelete(
      sessionId: id,
      profile: profile,
      requestId: fence.requestId,
      expectedRevision: fence.revision,
      expectedGeneration: fence.generation,
    ),
  );

  Future<Response<Object>> _patch(
    String id, {
    required String? profile,
    String? title,
    bool? pinned,
    bool? archived,
    bool? unread,
    int? revision,
    int? generation,
  }) async {
    return _fenced(
      id,
      profile,
      revision,
      generation,
      (fence) => _api.renameSessionEndpointApiSessionsSessionIdPatch(
        sessionId: id,
        sessionRename: SessionRename(
          requestId: fence.requestId,
          expectedRevision: fence.revision,
          expectedGeneration: fence.generation,
          profile: profile,
          title: title,
          pinned: pinned,
          archived: archived,
          unread: unread,
        ),
      ),
    );
  }

  /// Sends one fenced mutation, and re-reads the counters once if the row
  /// moved meanwhile: another window's write, or a generation a claim reset.
  /// The second refusal is the caller's to report.
  Future<Response<Object>> _fenced(
    String id,
    String? profile,
    int? revision,
    int? generation,
    Future<Response<Object>> Function(_SessionFence fence) send,
  ) async {
    final fence = await _fence(id, profile, revision, generation);
    try {
      return await send(fence);
    } on DioException catch (error) {
      if (!_staleFence(error)) rethrow;
      return send(await _fence(id, profile, null, null));
    }
  }

  /// A 409 whose counters are the stale side: the row moved after the read
  /// that named it.
  static bool _staleFence(DioException error) {
    if (error.response?.statusCode != 409) return false;
    final detail = switch (error.response?.data) {
      {'detail': final String detail} => detail,
      _ => '',
    };
    return detail == 'revision_conflict' || detail == 'stale_generation';
  }

  /// The row a committed mutation leaves, so the next one names it.
  static SessionMutation _written(Object? body) {
    final revision = body is Map ? body['revision'] : null;
    final generation = body is Map ? body['execution_generation'] : null;
    return SessionMutation(
      revision: revision is int ? revision : null,
      generation: generation is int ? generation : null,
    );
  }

  /// What a session mutation carries since Hermes 0.23: a fresh receipt id and
  /// the row's runtime counters, so a stale view is refused (409) instead of
  /// overwriting a change made elsewhere. A Hermes without the fence has no
  /// snapshot route and needs none.
  Future<_SessionFence> _fence(
    String id,
    String? profile,
    int? revision,
    int? generation,
  ) async {
    final requestId = const Uuid().v4();
    if (revision != null) {
      return _SessionFence(requestId, revision, generation);
    }
    final Object? snapshot;
    try {
      snapshot =
          (await _api
                  .getSessionMutationSnapshotApiSessionsSessionIdMutationSnapshotGet(
                    sessionId: id,
                    profile: profile,
                  ))
              .data;
    } on DioException catch (error) {
      // No such route: a Hermes before the fence. It ignores the parameters
      // and refuses nothing, so nothing new is sent.
      if (error.response?.statusCode == 404) {
        return const _SessionFence(null, null, null);
      }
      rethrow;
    }
    // An absent row is revision zero by the owner's contract, so a delete of
    // a session that is already gone still reads as the success it is.
    return _SessionFence(
      requestId,
      snapshot is Map && snapshot['runtime_revision'] is int
          ? snapshot['runtime_revision'] as int
          : 0,
      snapshot is Map && snapshot['runtime_generation'] is int
          ? snapshot['runtime_generation'] as int
          : null,
    );
  }

  /// The newest rows of a session; the dashboard caps this at 500.
  ///
  /// [profile] must be the one [sessionId] was listed under: another profile
  /// may hold a different session with the same id.
  Future<List<ChatMessage>> loadMessages(
    String sessionId, {
    String? profile,
  }) async {
    final response = await _api
        .getSessionMessagesApiSessionsSessionIdMessagesGet(
          sessionId: sessionId,
          profile: profile,
        );
    return _toMessages(sessionId, _rows(response.data, 'messages'));
  }

  /// [limit] rows of the session, skipping the [offset] newest ones. A tool's
  /// result is a row of its own after the call, so a page that starts at a
  /// call would lose it: each older page reads [_overlap] newer rows again,
  /// and callers drop the messages they already hold.
  Future<MessagePage> loadMessagePage(
    String sessionId, {
    String? profile,
    int limit = 100,
    int offset = 0,
    CancelToken? cancelToken,
  }) async {
    final reread = min(offset, _overlap);
    final response = await _api
        .getSessionMessagesApiSessionsSessionIdMessagesGet(
          sessionId: sessionId,
          profile: profile,
          limit: limit + reread,
          offset: offset - reread,
          order: 'latest',
          cancelToken: cancelToken,
        );
    final rows = _rows(response.data, 'messages');
    return MessagePage(
      messages: _toMessages(sessionId, rows),
      rows: max(0, rows.length - reread),
      hasMore: rows.length >= limit + reread,
    );
  }

  static const _overlap = 20;

  static List<ChatMessage> _toMessages(
    String sessionId,
    List<Map<String, dynamic>> rows,
  ) {
    final results = {
      for (final row in rows)
        if (row case {
          'role': 'tool',
          'tool_call_id': final String id,
          'content': final String content,
        })
          id: content,
    };
    final messages = <ChatMessage>[];
    for (final row in rows) {
      final role = switch (row['role']) {
        'user' => ChatRole.user,
        'assistant' => ChatRole.assistant,
        _ => null,
      };
      if (role == null) continue;
      // A message's id comes from its row: without one it could not be told
      // from another row's.
      final rowId = row['id'];
      if (rowId == null) continue;
      final displayKind = switch (row['display_kind']) {
        final String kind when kind.isNotEmpty => kind,
        _ => null,
      };
      // Model-facing scaffolding: a compaction handoff without a live ask, a
      // recovery nudge. Hermes never shows it and never counts it as a turn.
      if (role == ChatRole.user && displayKind == 'hidden') continue;
      final metadata = row['display_metadata'] is String
          ? _decode(row['display_metadata'] as String)
          : row['display_metadata'];
      final displayText = metadata is Map && metadata['display_text'] is String
          ? metadata['display_text'] as String
          : null;
      // A compaction carrier keeps the summary of everything before it in
      // `content` and the user's own ask in `display_content`, and a steer
      // keeps its marker there; only the words the user wrote are the prompt.
      // A carrier with images keeps its ask as a list of parts.
      final content = switch (row['display_content']) {
        final Object shown
            when role == ChatRole.user && (shown is String || shown is List) =>
          shown,
        _ => row['content'],
      };
      // An assistant's own text is shown as it is; only what the user
      // attached is read back from reference lines.
      final stored = role == ChatRole.user || content is! String
          ? parseStoredContent(content)
          : StoredContent(content, const []);
      if (stored == null) continue;
      final reasoning = switch (row['reasoning']) {
        final String text => text,
        _ => '',
      };
      final toolCalls = _toolCalls(row['tool_calls'], reasoning, results);
      // A turn's text was written before the calls it made, so it renders
      // ahead of them, as it did live.
      final before = role == ChatRole.assistant && toolCalls.isNotEmpty;
      final prose = displayText?.trim().isNotEmpty == true
          ? displayText!
          : stored.text;
      messages.add(
        ChatMessage(
          id: '$sessionId-$rowId',
          canonicalRow: DurableReactionRow.decode(row),
          role: role,
          content: before ? '' : stored.text,
          displayText: before ? null : displayText,
          displayKind: displayKind,
          finishReason: switch (row['finish_reason']) {
            final String reason when reason.isNotEmpty => reason,
            _ => null,
          },
          sealedProse: before && prose.trim().isNotEmpty
              ? [SealedProse(prose, beforeToolCall: 0)]
              : const [],
          createdAt: _time(row['timestamp']),
          toolCalls: toolCalls,
          attachments: role == ChatRole.user ? stored.attachments : const [],
          reasoning: toolCalls.isEmpty ? reasoning : '',
        ),
      );
    }
    return messages;
  }

  static List<Map<String, dynamic>> _rows(Object? body, String key) {
    final list = body is Map ? body[key] : null;
    if (list is! List) return const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  static String _title(Map<String, dynamic> row) {
    for (final key in const ['title', 'preview']) {
      final value = row[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return kUntitledChat;
  }

  static DateTime _time(Object? epochSeconds) => epochSeconds is num
      ? DateTime.fromMillisecondsSinceEpoch((epochSeconds * 1000).round())
      : DateTime.fromMillisecondsSinceEpoch(0);

  /// A turn's [reasoning] led to its first call, so it goes on that one. Each
  /// call gets the [results] row that answers its id.
  static List<ToolCall> _toolCalls(
    Object? raw,
    String reasoning,
    Map<String, String> results,
  ) {
    if (raw is! List) return const [];
    final calls = <ToolCall>[];
    for (final call in raw.whereType<Map<String, dynamic>>()) {
      if (call['function'] case {'name': final String name} && final Map fn) {
        final arguments = switch (fn['arguments']) {
          final String text => text,
          final Map map => jsonEncode(map),
          _ => '',
        };
        final args = switch (_decode(arguments)) {
          final Map<String, Object?> map when map.isNotEmpty => map,
          _ => null,
        };
        final id = call['id'] is String ? call['id'] as String : '';
        final result = results[id];
        final data = result == null ? null : _decode(result);
        calls.add(
          ToolCall(
            id: id,
            name: name,
            summary: args == null ? arguments : _preview(args),
            args: args,
            status: result == null
                ? ToolCallStatus.completed
                : toolResultStatus(data ?? result, name: name),
            result: result ?? '',
            resultData: data,
            reasoning: calls.isEmpty ? reasoning : '',
          ),
        );
      }
    }
    return calls;
  }

  static Object? _decode(String text) {
    final trimmed = text.trimLeft();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return null;
    try {
      return jsonDecode(trimmed);
    } on FormatException {
      return null;
    }
  }

  /// The argument a call works on, for its one-line summary: the command,
  /// path, query or URL when it has one, else its first text argument.
  static String _preview(Map<String, Object?> args) {
    for (final key in const ['command', 'path', 'query', 'url', 'pattern']) {
      if (args[key] case final String value when value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    for (final value in args.values) {
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }
}

/// What a committed session mutation leaves behind: the row's new runtime
/// counters, which the next mutation must name. Nulls when the server did not
/// send them (an older Hermes).
class SessionMutation {
  const SessionMutation({this.revision, this.generation});

  final int? revision;
  final int? generation;
}

/// The identity a session mutation carries (see [_fence]): a receipt id and
/// the row's runtime counters, either of which is null on a server without the
/// fence.
class _SessionFence {
  const _SessionFence(this.requestId, this.revision, this.generation);

  /// Null on a server without the fence, which is sent nothing new.
  final String? requestId;
  final int? revision;
  final int? generation;
}

/// The title of a session that has neither a title nor a preview.
const kUntitledChat = 'Untitled chat';
