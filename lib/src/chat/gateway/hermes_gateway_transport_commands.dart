part of 'hermes_gateway_transport.dart';

/// Slash commands, the runtime session they run in, and attachments.
extension _Commands on HermesGatewayTransport {
  Future<List<SlashCommand>> _slashCommands({
    String? threadId,
    String? profile,
  }) async {
    final client = await _client();
    final runtimeId = threadId == null
        ? null
        : await _commandRuntime(client, threadId, profile);
    final result = await _call(client, 'commands.catalog', {
      'session_id': ?runtimeId,
      'profile': ?profile,
    });
    final pairs = result['pairs'];
    if (pairs is! List) return const [];
    final metadata = result['commands'];
    return [
      for (final pair in pairs)
        if (pair is List &&
            pair.length >= 2 &&
            pair[0] is String &&
            pair[1] is String &&
            (pair[0] as String).startsWith('/') &&
            !{'terminal', 'hidden'}.contains(
              metadata is Map && metadata[pair[0]] is Map
                  ? (metadata[pair[0]] as Map)['desktop']
                  : null,
            ))
          SlashCommand(pair[0] as String, pair[1] as String),
    ];
  }

  Future<SlashCommandResult> _runSlashCommand({
    String? threadId,
    String? profile,
    required String command,
  }) async {
    final client = await _client();
    final session = threadId == null
        ? await _call(client, 'session.create', {
            'profile': ?profile,
            'source': gatewaySessionSourceFor(),
          })
        : null;
    final runtimeId = threadId == null
        ? _requiredText(session!['session_id'])
        : await _commandRuntime(client, threadId, profile);
    final storedId = threadId ?? _requiredText(session!['stored_session_id']);
    var current = command.trim().replaceFirst(RegExp(r'^/'), '');
    for (var depth = 0; depth < 5; depth++) {
      Map<String, Object?> result;
      try {
        result = await _call(client, 'slash.exec', {
          'session_id': runtimeId,
          'command': current,
        });
      } on GatewayRpcException catch (error) {
        if (error.code != 4018) rethrow;
        final parts = current.split(RegExp(r'\s+'));
        result = await _call(client, 'command.dispatch', {
          'session_id': runtimeId,
          'name': parts.first,
          'arg': current.substring(parts.first.length).trimLeft(),
        });
      }
      final type = result['type'];
      if (type == 'alias') {
        final target = result['target'];
        if (target is! String || target.trim().isEmpty) break;
        final targetCommand = target.trim().replaceFirst(RegExp(r'^/'), '');
        final name = current.split(RegExp(r'\s+')).first;
        final args = current.substring(name.length).trimLeft();
        current = args.isEmpty ? targetCommand : '$targetCommand $args';
        continue;
      }
      final prompt = (type == 'send' || type == 'skill')
          ? _text(result['message'])
          : null;
      return SlashCommandResult(
        threadId: storedId,
        output: _text(result['output']) ?? _text(result['notice']) ?? '',
        prompt: prompt,
        display: _text(result['display']),
        prefill: type == 'prefill' ? _text(result['message']) : null,
      );
    }
    throw const FormatException('Could not resolve slash command');
  }

  /// A string field of a gateway answer; null when the server sent another type.
  static String? _text(Object? value) => value is String ? value : null;

  /// Like [_text], for a field the answer cannot do without.
  static String _requiredText(Object? value) =>
      value is String ? value : throw const FormatException('Missing id');

  Future<String> _commandRuntime(
    GatewayRpcClient client,
    String storedId,
    String? profile,
  ) async {
    final owner = (profile, storedId);
    final active = _runtimeOf[owner] ?? _idle[owner]?.runtimeId;
    if (active != null) return active;
    final session = await _call(client, 'session.resume', {
      'session_id': storedId,
      'profile': ?profile,
      'source': gatewaySessionSourceFor(),
    });
    return session['session_id'] as String;
  }

  /// How long an attachment may go unanswered: the frame is queued at once
  /// and sent while the clock runs, so the time to upload it (one second per
  /// 64 KB, a 0.5 Mbit/s uplink) comes on top of [longTimeout].
  Duration _uploadTimeout(String encoded) =>
      longTimeout + Duration(seconds: encoded.length ~/ 65536);

  /// Makes [attachments] available to the agent: an image is queued on the
  /// session (its path goes to [queued]), any other file is staged and its
  /// `@file:` reference returned for the prompt text.
  Future<List<String>> _attach(
    GatewayRpcClient client,
    String sessionId,
    List<OutgoingAttachment> attachments,
    List<String> queued, {
    required bool Function() reclaimed,
  }) async {
    final references = <String>[];
    for (final attachment in attachments) {
      if (reclaimed()) return references;
      final name = attachment.name;
      final Uint8List bytes;
      try {
        bytes = await attachment.read();
      } on Object {
        throw AttachmentException(
          attachmentFailedMessage(name, kAttachmentUnreadable),
        );
      }
      if (reclaimed()) return references;
      if (bytes.length > kMaxAttachmentBytes) {
        throw AttachmentException(attachmentTooLargeMessage(name));
      }
      final encoded = base64Encode(bytes);
      try {
        if (attachment.kind == AttachmentKind.image) {
          try {
            final result = await client.requestWithin(
              'image.attach_bytes',
              {
                'session_id': sessionId,
                'content_base64': encoded,
                'filename': name,
              },
              timeout: _uploadTimeout(encoded),
              onLateResult: (late) {
                // The server queued the image after this send gave up: take it
                // off again, or the session's next prompt would carry it.
                if (late['path'] case final String path) {
                  unawaited(_detach(client, sessionId, [path]));
                }
              },
            );
            if (result['path'] case final String path) queued.add(path);
            continue;
          } on GatewayRpcException catch (error) {
            // Not a format the model can see, but the agent can still open it.
            if (error.code != _unsupportedImage) rethrow;
          }
        }
        if (reclaimed()) return references;
        final result = await client.requestWithin('file.attach', {
          'session_id': sessionId,
          'name': name,
          'data_url':
              'data:${attachment.mimeType ?? 'application/octet-stream'}'
              ';base64,$encoded',
        }, timeout: _uploadTimeout(encoded));
        final reference = result['ref_text'];
        if (reference is! String || reference.isEmpty) {
          throw AttachmentException(
            attachmentFailedMessage(name, 'the server sent no reference.'),
          );
        }
        references.add(reference);
      } on GatewayRpcException catch (error) {
        throw AttachmentException(
          error.code == kGatewayMethodNotFound
              ? kAttachmentsUnsupportedMessage
              : attachmentFailedMessage(name, error.message),
        );
      }
    }
    return references;
  }

  Future<void> _detach(
    GatewayRpcClient client,
    String sessionId,
    List<String> queued,
  ) async {
    for (final path in queued) {
      try {
        await client.request('image.detach', {
          'session_id': sessionId,
          'path': path,
        });
      } on Object {
        // Best effort: the send already failed for another reason.
      }
    }
  }
}
