import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/widgets/reply_duration.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));
  final start = DateTime(2026, 11, 30, 10, 40);

  group('replyTook', () {
    test('a pair gives the span between the two instants', () {
      expect(
        replyTook(start, start.add(const Duration(seconds: 75))),
        const Duration(seconds: 75),
      );
    });

    test('a missing start or finish gives no duration', () {
      expect(replyTook(null, start), isNull);
      expect(replyTook(start, null), isNull);
      expect(replyTook(null, null), isNull);
    });

    test('a finish before the start gives no duration', () {
      expect(
        replyTook(start, start.subtract(const Duration(seconds: 1))),
        isNull,
      );
    });

    test('the same instant is a zero span, not a missing one', () {
      expect(replyTook(start, start), Duration.zero);
    });

    test('a local finish and a UTC start compare as instants', () {
      final utcStart = start.toUtc();
      expect(
        replyTook(utcStart, start.add(const Duration(seconds: 3))),
        const Duration(seconds: 3),
      );
    });
  });

  group('formatReplyDuration', () {
    test('under a second', () {
      expect(formatReplyDuration(en, Duration.zero), 'took under a second');
      expect(
        formatReplyDuration(en, const Duration(milliseconds: 999)),
        'took under a second',
      );
    });

    test('whole seconds', () {
      expect(
        formatReplyDuration(en, const Duration(seconds: 1)),
        'took 1 second',
      );
      expect(
        formatReplyDuration(en, const Duration(seconds: 59)),
        'took 59 seconds',
      );
    });

    test('minutes, with the seconds only when they are not zero', () {
      expect(
        formatReplyDuration(en, const Duration(seconds: 60)),
        'took 1 minute',
      );
      expect(
        formatReplyDuration(en, const Duration(seconds: 61)),
        'took 1 minute 1 second',
      );
      expect(
        formatReplyDuration(en, const Duration(seconds: 119)),
        'took 1 minute 59 seconds',
      );
    });

    test('hours, with the minutes only when they are not zero', () {
      expect(formatReplyDuration(en, const Duration(hours: 1)), 'took 1 hour');
      expect(
        formatReplyDuration(en, const Duration(hours: 1, minutes: 1)),
        'took 1 hour 1 minute',
      );
      expect(
        formatReplyDuration(en, const Duration(hours: 2, minutes: 5)),
        'took 2 hours 5 minutes',
      );
    });

    test('German agrees with the number', () {
      expect(
        formatReplyDuration(de, const Duration(seconds: 1)),
        'dauerte 1 Sekunde',
      );
      expect(
        formatReplyDuration(de, const Duration(seconds: 2)),
        'dauerte 2 Sekunden',
      );
      expect(
        formatReplyDuration(de, const Duration(minutes: 1, seconds: 5)),
        'dauerte 1 Minute 5 Sekunden',
      );
      expect(
        formatReplyDuration(de, const Duration(hours: 2, minutes: 1)),
        'dauerte 2 Stunden 1 Minute',
      );
      expect(
        formatReplyDuration(de, const Duration(milliseconds: 200)),
        'dauerte unter einer Sekunde',
      );
    });
  });
}
