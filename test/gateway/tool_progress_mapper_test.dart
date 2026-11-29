import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/gateway/gateway_event_mapper.dart';
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';

ChatEvent? map(Map<String, Object?> payload) => mapGatewayEvent(
  GatewayEvent(type: 'tool.progress', sessionId: 'runtime', payload: payload),
);

ToolProgressUpdated progressOf(Map<String, Object?> payload) =>
    map(payload)! as ToolProgressUpdated;

void main() {
  test('a full report maps every field the card can use', () {
    final event = progressOf({
      'tool_id': 'call-1',
      'name': 'index_repository',
      'progress': 42,
      'total': 100,
      'percent': 42,
      'message': 'Indexing lib/src',
    });
    expect(event.toolId, 'call-1');
    expect(event.runtimeId, 'runtime');
    expect(event.progress.progress, 42);
    expect(event.progress.total, 100);
    expect(event.progress.percent, 42);
    expect(event.progress.message, 'Indexing lib/src');
  });

  test(
    'a frame without a percent keeps none, whatever progress and total say',
    () {
      final event = progressOf({
        'tool_id': 'call-1',
        'name': 'index_repository',
        'progress': 3,
        'total': 12,
      });
      expect(event.progress.percent, isNull);
      expect(event.progress.total, 12);
      expect(event.progress.message, isNull);
      // There is nothing to draw: no percentage and no line.
      expect(event.progress.isEmpty, isTrue);
    },
  );

  test('a message alone is shown without a percentage', () {
    final event = progressOf({
      'tool_id': 'call-1',
      'name': 'index_repository',
      'progress': 3,
      'message': 'Reading lib/src/chat',
    });
    expect(event.progress.percent, isNull);
    expect(event.progress.message, 'Reading lib/src/chat');
    expect(event.progress.isEmpty, isFalse);
  });

  test('a percentage outside 0 to 100 is clamped', () {
    expect(
      progressOf({'tool_id': 'c', 'progress': 1, 'percent': 140})
          .progress
          .percent,
      100,
    );
    expect(
      progressOf({'tool_id': 'c', 'progress': 1, 'percent': -4})
          .progress
          .percent,
      0,
    );
  });

  test(
    'a missing or mistyped field never throws and drops what it cannot use',
    () {
      for (final payload in <Map<String, Object?>>[
        const {},
        {'progress': 1},
        {'tool_id': '', 'progress': 1},
        {'tool_id': 7, 'progress': 1},
        {'tool_id': 'c'},
        {'tool_id': 'c', 'progress': 'half'},
        {
          'tool_id': ['c'],
          'progress': null,
        },
      ]) {
        expect(map(payload), isNull, reason: '$payload');
      }

      // The fields the card does not need may be missing or of another type.
      final event = progressOf({
        'tool_id': 'c',
        'progress': 1,
        'total': 'many',
        'percent': 'half',
        'message': 3,
      });
      expect(event.progress.total, isNull);
      expect(event.progress.percent, isNull);
      expect(event.progress.message, isNull);
      expect(event.progress.progress, 1);
    },
  );

  test('a non-finite number never throws', () {
    expect(
      () => map({'tool_id': 'c', 'progress': 1, 'percent': double.nan}),
      returnsNormally,
    );
    expect(
      map({'tool_id': 'c', 'progress': 1, 'percent': double.nan}),
      isA<ToolProgressUpdated>().having(
        (e) => e.progress.percent,
        'percent',
        isNull,
      ),
    );
    expect(map({'tool_id': 'c', 'progress': double.infinity}), isNull);
    final total = map({'tool_id': 'c', 'progress': 1, 'total': double.nan});
    expect((total! as ToolProgressUpdated).progress.total, isNull);
  });

  test('a truncated or scrambled payload is dropped, never thrown', () {
    const sample =
        '{"tool_id":"call-1","name":"index","progress":1,"percent":2,'
        '"message":"Indexing"}';
    for (var cut = 0; cut <= sample.length; cut++) {
      expect(
        () => map(decodeOrEmpty(sample.substring(0, cut))),
        returnsNormally,
        reason: 'cut at $cut',
      );
    }
    for (final odd in <Object?>[
      null,
      true,
      3,
      1.5,
      'text',
      [1, 2],
    ]) {
      expect(() => map({'tool_id': odd, 'progress': odd}), returnsNormally);
    }
  });
}

/// What the socket decoder hands the mapper for text that is not a JSON
/// object: an empty payload, which maps to nothing.
Map<String, Object?> decodeOrEmpty(String text) {
  try {
    final decoded = jsonDecode(text);
    return decoded is Map ? decoded.cast<String, Object?>() : const {};
  } on FormatException {
    return const {};
  }
}
