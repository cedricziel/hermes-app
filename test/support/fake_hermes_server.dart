import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:hermes_app/src/api/hermes_api_client.dart';

typedef FakeResponse = ({int status, Object? body});

/// A binary body that announces a `Content-Length` of its own, such as a
/// 60 MB file whose headers arrive before any of it.
class FakeFile {
  const FakeFile(this.bytes, {required this.announcedLength});

  final Uint8List bytes;
  final int announcedLength;
}

/// A text body announced as JSON, such as a truncated JSON error.
class FakeJsonBody {
  const FakeJsonBody(this.text);

  final String text;
}

/// A body that announces `application/json` and whose stream fails after
/// [prefix], such as a connection that closes mid-body.
class FakeBrokenBody {
  const FakeBrokenBody(this.prefix);

  final String prefix;
}

/// Stands in for the Hermes dashboard at the HTTP layer, so tests drive the
/// real generated client and the real Dio pipeline rather than a mock of it.
class FakeHermesServer implements HttpClientAdapter {
  /// A dashboard launched with the `default` profile, which is what a chat
  /// with no profile of its own works in. A test of another launch profile
  /// answers `/api/profiles/active` itself.
  FakeHermesServer() {
    on('GET', '/api/profiles/active', {
      'active': 'default',
      'current': 'default',
    });
  }

  final _routes = <_Route>[];

  /// Every request the client sent, in order.
  final List<RequestOptions> requests = [];

  /// Fails a request with a receive timeout when its answer takes longer than
  /// the request's `receiveTimeout`, as a real adapter does. Off by default:
  /// widget tests that hold an answer back would be left with a pending timer.
  bool honourReceiveTimeouts = false;

  /// Answers [method] [path] with [body]: a [String] is served as is (an HTML
  /// page), a [Uint8List] as a binary file, anything else as JSON. With [query], only requests carrying those
  /// parameters match, and they win over a route without.
  void on(
    String method,
    String path,
    Object? body, {
    int status = 200,
    Map<String, String> query = const {},
  }) => onRequest(
    method,
    path,
    (_) => (status: status, body: body),
    query: query,
  );

  /// Answers by looking at the request, and may hold the answer back to let a
  /// test observe the app while a call is in flight.
  void onRequest(
    String method,
    String path,
    FutureOr<FakeResponse> Function(RequestOptions request) respond, {
    Map<String, String> query = const {},
  }) {
    _routes
      ..removeWhere(
        (r) =>
            r.method == method && r.path == path && mapEquals(r.query, query),
      )
      ..add(_Route(method, path, query, respond));
  }

  _Route? _match(RequestOptions options) {
    _Route? best;
    for (final route in _routes) {
      if (route.method != options.method || route.path != options.path) {
        continue;
      }
      final matches = route.query.entries.every(
        (e) => options.queryParameters[e.key]?.toString() == e.value,
      );
      if (matches && (best == null || route.query.length > best.query.length)) {
        best = route;
      }
    }
    return best;
  }

  Iterable<RequestOptions> requestsTo(String method, String path) =>
      requests.where((r) => r.method == method && r.path == path);

  Dio dio() =>
      Dio(BaseOptions(baseUrl: 'http://hermes.test'))..httpClientAdapter = this;

  HermesApiClient client() => HermesApiClient(dio());

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final route = _match(options);
    final Future<FakeResponse> answer = route == null
        ? Future.value((status: 404, body: {'detail': 'Not Found'}))
        : Future.value(route.respond(options));
    final limit = options.receiveTimeout;
    final (:status, :body) = honourReceiveTimeouts && limit != null
        ? await answer.timeout(
            limit,
            onTimeout: () => throw DioException.receiveTimeout(
              timeout: limit,
              requestOptions: options,
            ),
          )
        : await answer;
    if (body is FakeBrokenBody) {
      final stream = StreamController<List<int>>();
      stream
        ..add(utf8.encode(body.prefix))
        ..addError(StateError('the body stream closed'));
      unawaited(stream.close());
      return ResponseBody(
        stream.stream.map(Uint8List.fromList),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (body is FakeJsonBody) {
      return ResponseBody.fromString(
        body.text,
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (body is FakeFile) {
      return ResponseBody.fromBytes(
        body.bytes,
        status,
        headers: {
          Headers.contentTypeHeader: ['application/octet-stream'],
          Headers.contentLengthHeader: ['${body.announcedLength}'],
        },
      );
    }
    if (body is Uint8List) {
      return ResponseBody.fromBytes(
        body,
        status,
        headers: {
          Headers.contentTypeHeader: ['application/octet-stream'],
        },
      );
    }
    final page = body is String;
    return ResponseBody.fromString(
      page ? body : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [
          page ? Headers.textPlainContentType : Headers.jsonContentType,
        ],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Route {
  const _Route(this.method, this.path, this.query, this.respond);

  final String method;
  final String path;
  final Map<String, String> query;
  final FutureOr<FakeResponse> Function(RequestOptions) respond;
}

/// The two routes that hand out files the agent made.
extension HermesMediaRoutes on FakeHermesServer {
  /// `GET /api/media?path=`: an image as a data URL.
  void onMedia(String path, List<int> image) => on(
    'GET',
    '/api/media',
    {'data_url': 'data:image/png;base64,${base64Encode(image)}'},
    query: {'path': path},
  );

  /// `GET /api/files/download?path=`: the file's raw bytes.
  void onDownload(String path, List<int> bytes) => on(
    'GET',
    '/api/files/download',
    Uint8List.fromList(bytes),
    query: {'path': path},
  );

  /// Refuses `GET /api/files/download` with [status], like the server does
  /// for a missing, forbidden or oversized file.
  void onDownloadFailure(int status) =>
      on('GET', '/api/files/download', {'detail': 'no'}, status: status);
}

/// The cron routes the Schedules screens call.
extension HermesCronRoutes on FakeHermesServer {
  /// `POST /api/cron/jobs/[jobId]/cancel`: the dashboard's cancel answer,
  /// with `cancelled` true when a run was in flight and false when none was.
  /// A null [cancelled] stands for a body the app cannot read.
  void onCronCancel(
    String jobId, {
    String profile = 'work',
    bool? cancelled = true,
  }) => on(
    'POST',
    '/api/cron/jobs/$jobId/cancel',
    {'success': true, 'cancelled': cancelled, 'job_id': jobId},
    query: {'profile': profile},
  );
}

/// The JSON body a request carried (the generated client sends it encoded).
Object? jsonBody(RequestOptions request) =>
    request.data is String ? jsonDecode(request.data as String) : request.data;

/// A `GET /api/sessions` row as the dashboard serialises it.
Map<String, Object?> sessionRow({
  required String id,
  String? title,
  String? preview,
  double startedAt = 1780000000,
  double? lastActive,
  bool pinned = false,
  bool archived = false,
  bool? unread,
  double? lastReadAt,
  String source = 'cli',
  int messageCount = 2,
}) => {
  'id': id,
  'source': source,
  'title': title,
  'model': 'hermes-4',
  'started_at': startedAt,
  'ended_at': null,
  'message_count': messageCount,
  'preview': preview,
  'archived': archived,
  'pinned': pinned,
  'last_active': lastActive ?? startedAt,
  'unread': ?unread,
  'last_read_at': ?lastReadAt,
};

/// A `GET /api/sessions/{id}` body: the stored session row, which has
/// `last_activity_at` and `last_read_at` but none of the list's computed
/// `last_active` or `unread`.
Map<String, Object?> sessionDetailRow({
  required String id,
  String? title,
  double startedAt = 1780000000,
  double? lastActivityAt,
  double? lastReadAt,
}) => {
  'id': id,
  'source': 'cli',
  'title': title,
  'model': 'hermes-4',
  'started_at': startedAt,
  'ended_at': null,
  'message_count': 2,
  'last_activity_at': lastActivityAt,
  'last_read_at': lastReadAt,
};

/// A `GET /api/sessions/{id}/messages` row.
Map<String, Object?> messageRow({
  required int id,
  required String role,
  Object? content,
  List<Object?>? toolCalls,
  String? toolName,
  String? toolCallId,
  Object? reasoning,
  String? finishReason,
  double timestamp = 1780000000,
}) => {
  'id': id,
  'role': role,
  'content': content,
  'tool_calls': toolCalls,
  'tool_name': toolName,
  'tool_call_id': toolCallId,
  'reasoning': reasoning,
  'finish_reason': finishReason,
  'timestamp': timestamp,
};

Map<String, Object?> sessionListBody(
  List<Map<String, Object?>> rows, {
  int? total,
  int limit = 50,
  int offset = 0,
}) => {
  'sessions': rows,
  'total': total ?? rows.length,
  'limit': limit,
  'offset': offset,
};

/// What `PATCH /api/sessions/{id}` answers: `ok`, the stored title and an echo
/// of each flag that was set.
Map<String, Object?> sessionPatchBody({
  String title = '',
  Map<String, bool> flags = const {},
}) => {'ok': true, 'title': title, ...flags};

Map<String, Object?> messageListBody(
  String sessionId,
  List<Map<String, Object?>> rows,
) => {
  'session_id': sessionId,
  'messages': rows,
  'pagination': {'limit': 100, 'offset': 0, 'returned': rows.length},
};

Map<String, Object?> functionCall(String name, String arguments) => {
  'id': 'call_$name',
  'type': 'function',
  'function': {'name': name, 'arguments': arguments},
};

/// A `GET /api/profiles` row as the dashboard serialises it.
Map<String, Object?> profileRow({
  required String name,
  bool isDefault = false,
  String? model,
  String? provider,
  String description = '',
  String displayName = '',
  int skillCount = 58,
  bool gatewayRunning = false,
}) => {
  'name': name,
  'path': '/home/hermes/$name',
  'is_default': isDefault,
  'model': model,
  'provider': provider,
  'has_env': false,
  'skill_count': skillCount,
  'gateway_running': gatewayRunning,
  'description': description,
  'description_auto': false,
  'display_name': displayName,
};

Map<String, Object?> profileListBody(List<Map<String, Object?>> rows) => {
  'profiles': rows,
};

/// One of a platform's `env_vars`, as the dashboard serialises it.
Map<String, Object?> envVarRow({
  required String key,
  String? prompt,
  bool required = false,
  bool isSet = false,
  String? redactedValue,
  String description = '',
  String help = '',
  bool isPassword = false,
  bool advanced = false,
}) => {
  'key': key,
  'required': required,
  'is_set': isSet,
  'redacted_value': isSet ? redactedValue ?? '***' : null,
  'description': description,
  'prompt': prompt ?? key,
  'help': help,
  'url': null,
  'is_password': isPassword,
  'advanced': advanced,
};

/// A `GET /api/messaging/platforms` entry as the dashboard serialises it.
Map<String, Object?> platformRow({
  required String id,
  required String name,
  String description = '',
  bool enabled = false,
  bool configured = false,
  String state = 'disabled',
  String? errorMessage,
  List<Map<String, Object?>> envVars = const [],
}) => {
  'id': id,
  'name': name,
  'description': description,
  'docs_url': 'https://example.com/$id',
  'enabled': enabled,
  'configured': configured,
  'gateway_running': false,
  'state': state,
  'error_code': errorMessage == null ? null : 'error',
  'error_message': errorMessage,
  'updated_at': null,
  'home_channel': null,
  'env_vars': envVars,
};

Map<String, Object?> platformListBody(List<Map<String, Object?>> rows) => {
  'env_path': '/home/hermes/.env',
  'gateway_start_command': 'hermes gateway start',
  'platforms': rows,
};

/// The reply to `POST /api/messaging/telegram/onboarding/start`.
Map<String, Object?> telegramPairingStartBody({String id = 'p1'}) => {
  'pairing_id': id,
  'suggested_username': 'hermes_1_bot',
  'deep_link': 'https://t.me/HermesBot?start=pair_$id',
  'qr_payload': 'https://t.me/HermesBot?start=pair_$id',
  'expires_at': '2026-09-19T10:57:52.075Z',
};

Map<String, Object?> activeProfileBody({
  required String active,
  String? current,
}) => {'active': active, 'current': current ?? active};

/// A `GET /api/skills` row as the dashboard serialises it.
Map<String, Object?> skillRow({
  required String name,
  String description = '',
  String? category,
  bool enabled = true,
  int usage = 0,
  String provenance = 'bundled',
  bool? locked,
}) => {
  'name': name,
  'description': description,
  'category': category,
  'enabled': enabled,
  'usage': usage,
  'provenance': provenance,
  'locked': ?locked,
};

/// A hub skill as `/api/skills/hub/*` serialises it.
Map<String, Object?> hubSkillRow({
  required String name,
  String? identifier,
  String description = '',
  String source = 'github',
  String trustLevel = 'community',
  List<String> tags = const [],
  String? category,
  bool? installed,
}) => {
  'name': name,
  'description': description,
  'source': source,
  'identifier': identifier ?? '$source/$name',
  'trust_level': trustLevel,
  'repo': null,
  'tags': tags,
  'category': ?category,
  'installed': ?installed,
};

/// What `GET /api/skills/hub/scan` answers.
Map<String, Object?> hubScanBody({
  String policy = 'allow',
  String verdict = 'safe',
  String summary = 'No findings',
  String reason = '',
  List<Map<String, Object?>> findings = const [],
  Map<String, int> counts = const {
    'critical': 0,
    'high': 0,
    'medium': 0,
    'low': 0,
  },
}) => {
  'name': 'web-scraper',
  'identifier': 'github/web-scraper',
  'source': 'github',
  'trust_level': 'community',
  'verdict': verdict,
  'summary': summary,
  'policy': policy,
  'policy_reason': reason,
  'findings': findings,
  'severity_counts': counts,
  'tier1': null,
};

Map<String, Object?> hubFindingRow({
  String severity = 'high',
  String description = 'Downloads and runs a remote script',
  String file = 'scripts/fetch.sh',
  int line = 12,
}) => {
  'severity': severity,
  'category': 'exfil',
  'file': file,
  'line': line,
  'description': description,
};

/// What `GET /api/actions/{name}/status` answers.
Map<String, Object?> jobStatusBody({
  String name = 'skills-install-web-scraper',
  bool running = false,
  int? exitCode = 0,
  int pid = 4242,
  List<String> lines = const [],
}) => {
  'name': name,
  'running': running,
  'exit_code': exitCode,
  'pid': pid,
  'lines': lines,
};

/// A `GET /api/mcp/servers` entry as the dashboard serialises it. Environment
/// values arrive redacted.
Map<String, Object?> mcpServerRow({
  required String name,
  String? url,
  String? command,
  List<String> args = const [],
  Map<String, String> env = const {},
  String? auth,
  bool? enabled = true,
}) => {
  'name': name,
  'transport': url != null ? 'http' : (command != null ? 'stdio' : 'unknown'),
  'url': url,
  'command': command,
  'args': args,
  'env': {for (final key in env.keys) key: '***'},
  'auth': auth,
  'enabled': ?enabled,
  'tools': null,
};

Map<String, Object?> mcpServerListBody(List<Map<String, Object?>> rows) => {
  'servers': rows,
};

/// A successful `POST /api/mcp/servers/{name}/test` answer.
Map<String, Object?> mcpTestBody({
  List<Map<String, Object?>> tools = const [],
  int prompts = 0,
  int resources = 0,
}) => {'ok': true, 'tools': tools, 'prompts': prompts, 'resources': resources};

Map<String, Object?> mcpToolRow({
  required String name,
  String description = '',
  int? schemaChars,
}) => {'name': name, 'description': description, 'schema_chars': ?schemaChars};

/// A failed `POST /api/mcp/servers/{name}/test` answer: HTTP 200, `ok: false`.
Map<String, Object?> mcpTestFailureBody(String error) => {
  'ok': false,
  'error': error,
  'tools': <Object?>[],
};

/// A `GET /api/mcp/catalog` entry as Hermes serialises it.
Map<String, Object?> mcpCatalogEntry({
  required String name,
  String description = '',
  String source = 'https://example.test/docs',
  String? url,
  String? command,
  List<String> args = const [],
  String authType = 'none',
  List<Map<String, Object?>> requiredEnv = const [],
  String? installUrl,
  String? installRef,
  List<String> bootstrap = const [],
  bool installed = false,
  bool enabled = false,
}) => {
  'name': name,
  'description': description,
  'source': source,
  'transport': url != null ? 'http' : 'stdio',
  'auth_type': authType,
  'required_env': requiredEnv,
  'command': command,
  'args': args,
  'url': url,
  'install_url': installUrl,
  'install_ref': installRef,
  'bootstrap': bootstrap,
  'default_enabled': null,
  'post_install': '',
  'suggest': null,
  'needs_install': installUrl != null,
  'installed': installed,
  'enabled': enabled,
};

Map<String, Object?> mcpCredentialRow({
  required String name,
  String? prompt,
  bool required = true,
}) => {'name': name, 'prompt': prompt ?? name, 'required': required};

Map<String, Object?> mcpCatalogBody(
  List<Map<String, Object?>> entries, {
  List<Map<String, Object?>> diagnostics = const [],
}) => {'entries': entries, 'diagnostics': diagnostics};

/// What `POST /api/mcp/catalog/install` answers.
Map<String, Object?> mcpInstallBody({required String name, String? action}) => {
  'ok': true,
  'name': name,
  'background': action != null,
  'action': ?action,
};

/// A snapshot of a dashboard OAuth flow, as the sign-in and status routes
/// answer it (the status route adds `tools`).
Map<String, Object?> mcpFlowBody({
  String flowId = 'flow-1',
  String server = 'asana',
  String status = 'authorization_required',
  String? authorizationUrl = 'https://auth.example/authorize?state=s1',
  String? error,
}) => {
  'flow_id': flowId,
  'server_name': server,
  'status': status,
  'authorization_url': authorizationUrl,
  'error': error,
};

/// A `GET /api/model/moa` answer as `normalize_moa_config` shapes it.
Map<String, Object?> moaConfigBody({String preset = 'default'}) => {
  'default_preset': preset,
  'active_preset': '',
  'presets': {
    preset: {
      'enabled': true,
      'reference_models': [
        {'provider': 'openai-codex', 'model': 'gpt-5.5', 'enabled': true},
        {'provider': '', 'model': ''},
        {
          'provider': 'openrouter',
          'model': 'deepseek/deepseek-v4-pro',
          'reasoning_effort': 'high',
          'enabled': false,
        },
      ],
      'aggregator': {
        'provider': 'openrouter',
        'model': 'anthropic/claude-opus-4.8',
      },
      'reference_temperature': 0.7,
      'aggregator_temperature': null,
      'reference_timeout': null,
      'degraded_reference_policy': 'loud',
      'fanout': 'user_turn',
    },
    'cheap': {
      'reference_models': [
        {'provider': 'nous', 'model': 'hermes-4-mini'},
      ],
      'aggregator': {'provider': 'nous', 'model': 'hermes-4'},
    },
  },
  'reference_models': const [],
  'aggregator': const {},
  'privacy_filter': '',
};
