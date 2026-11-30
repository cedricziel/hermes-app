import 'package:flutter/widgets.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart' show TextMessage;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/chat_message_kinds.dart';
import 'package:hermes_app/src/chat/chat_message_mapper.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/chat_reply.dart';
import 'package:hermes_app/src/chat/chat_transport.dart' show ReplyCompleted;
import 'package:hermes_app/src/chat/widgets/day_separator.dart';
import 'package:hermes_app/src/chat/widgets/relative_time.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));
  final now = DateTime(2026, 11, 30, 14, 30);

  group('daySeparatorLabel', () {
    test('names the current local day Today', () {
      expect(
        daySeparatorLabel(en, DateTime(2026, 11, 30, 0, 5), now: now),
        'Today',
      );
    });

    test('names the day before Yesterday', () {
      expect(
        daySeparatorLabel(en, DateTime(2026, 11, 29, 23, 55), now: now),
        'Yesterday',
      );
    });

    test('names an older day with its localized date', () {
      final at = DateTime(2026, 11, 20, 9);
      expect(
        daySeparatorLabel(en, at, now: now),
        DateFormat.MMMMd('en').format(at),
      );
      expect(
        daySeparatorLabel(de, at, now: now),
        DateFormat.MMMMd('de').format(at),
      );
    });

    test('keeps the year for a day in another year', () {
      final at = DateTime(2025, 12, 31, 9);
      expect(
        daySeparatorLabel(en, at, now: now),
        DateFormat.yMMMMd('en').format(at),
      );
    });

    test('German says Heute and Gestern', () {
      expect(daySeparatorLabel(de, now, now: now), 'Heute');
      expect(
        daySeparatorLabel(de, DateTime(2026, 11, 29, 12), now: now),
        'Gestern',
      );
    });
  });

  group('local calendar days', () {
    test('a message just after midnight opens a new day', () {
      expect(
        startsNewLocalDay(
          DateTime(2026, 12, 1, 0, 5),
          DateTime(2026, 11, 30, 23, 55),
        ),
        isTrue,
      );
    });

    test('elapsed hours do not open a day', () {
      expect(
        startsNewLocalDay(
          DateTime(2026, 11, 30, 23, 55),
          DateTime(2026, 11, 30, 0, 5),
        ),
        isFalse,
      );
    });

    test('two offsets of one instant stay on the same local day', () {
      final utc = DateTime.utc(2026, 11, 30, 22, 30);
      final sameInstant = DateTime.parse('2026-12-01T00:30:00+02:00');
      expect(sameInstant.isAtSameMomentAs(utc), isTrue);
      expect(localDayOf(utc), localDayOf(sameInstant));
      expect(startsNewLocalDay(utc, sameInstant), isFalse);
    });

    test('a missing earlier time opens no day', () {
      expect(startsNewLocalDay(DateTime(2026, 12, 1), null), isFalse);
      expect(startsNewLocalDay(null, DateTime(2026, 11, 30)), isFalse);
    });
  });

  group('clockTimeLabel', () {
    test('formats the local time', () {
      expect(clockTimeLabel(en, DateTime(2026, 11, 30, 10, 40)), '10:40');
      expect(clockTimeLabel(de, DateTime(2026, 11, 30, 10, 40)), '10:40');
    });
  });

  group('a reply that finishes', () {
    test('records when it finished and carries it to its text', () {
      final start = DateTime(2026, 11, 30, 10, 40);
      final reply = ChatMessage(
        id: 'r1',
        role: ChatRole.assistant,
        content: '',
        createdAt: start,
        status: MessageStatus.thinking,
      );
      expect(reply.finishedAt, isNull);

      applyReplyEvent(reply, const ReplyCompleted('Done'));

      expect(reply.finishedAt, isNotNull);
      expect(reply.finishedAt!.isAfter(start), isTrue);
      final shown = chatMessageToFlyer(reply).whereType<TextMessage>().single;
      expect(shown.metadata?[kMetaFinishedAt], reply.finishedAt);
      expect(shown.createdAt, start.toUtc());
    });
  });
}
