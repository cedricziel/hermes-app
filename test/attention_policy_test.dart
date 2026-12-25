import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/notifications/attention_policy.dart';
import 'package:hermes_app/src/notifications/local_notification_service.dart'
    show notificationPayload;
import 'package:hermes_app/src/notifications/request_notifications.dart';

ChatThread _thread([String id = 't1']) =>
    ChatThread(id: id, title: 'Release notes', updatedAt: DateTime(2026));

const _approval = ApprovalRequest(
  requestId: 'r1',
  command: 'rm -rf build',
  description: 'delete files',
  choices: ['once', 'deny'],
);

const _unsupported = UnsupportedRequest(
  requestId: 'r3',
  kind: UnsupportedKind.secret,
);

const _question = ClarifyRequest(
  requestId: 'r2',
  questions: [ClarifyQuestion(qid: '', question: 'Which colour?')],
);

AttentionNotification? _for(
  ChatEvent event, {
  bool focused = false,
  String? selected,
  bool enabled = true,
  String? profile,
}) => attentionFor(
  event: event,
  thread: _thread(),
  appFocused: focused,
  selectedThreadId: selected,
  enabled: enabled,
  profile: profile,
);

bool _wellFormed(String text) {
  final units = text.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    final high = unit >= 0xd800 && unit <= 0xdbff;
    final low = unit >= 0xdc00 && unit <= 0xdfff;
    if (high) {
      if (i + 1 >= units.length) return false;
      final next = units[i + 1];
      if (next < 0xdc00 || next > 0xdfff) return false;
      i++;
    } else if (low || unit == 0xfffd) {
      return false;
    }
  }
  return true;
}

void main() {
  group('replyPreview', () {
    test('keeps a short reply as it is', () {
      expect(replyPreview('Done.'), 'Done.');
    });

    test('preserves paragraphs', () {
      expect(replyPreview('  a\n\n  b\tc '), 'a\n\nb\tc');
    });

    test('strips formatting before cutting a reply', () {
      expect(
        replyPreview('[Read](https://example.com/${'x' * 200}) **done**'),
        'Read done',
      );
    });

    test('cuts a long reply at 120 characters with an ellipsis', () {
      expect(replyPreview('x' * 200), '${'x' * 120}…');
    });

    test('does not add an ellipsis at exactly 120 characters', () {
      expect(replyPreview('x' * 120), 'x' * 120);
    });

    test('does not split an emoji at the limit', () {
      final preview = replyPreview('${'x' * 119}😀 and more');

      expect(preview, '${'x' * 119}😀…');
      expect(_wellFormed(preview), isTrue);
    });

    test('does not cut a joined emoji in the middle', () {
      const family = '👨‍👩‍👧‍👦';
      final preview = replyPreview('${'x' * 119}$family and more');

      expect(preview, '${'x' * 119}$family…');
      expect(_wellFormed(preview), isTrue);
    });

    test('counts a joined emoji as one character', () {
      const family = '👨‍👩‍👧‍👦';

      expect(replyPreview(family * 120), family * 120);
    });
  });

  group('replyReadyNotification', () {
    AttentionNotification note({
      String text = '**Done** with it.',
      bool failed = false,
      bool appLock = false,
    }) => replyReadyNotification(
      threadId: 't1',
      title: 'Release notes',
      text: text,
      profile: 'work',
      failed: failed,
      appLock: appLock,
    );

    test('a finished reply shows its preview under its chat', () {
      final n = note();

      expect(n.threadId, 't1');
      expect(n.profile, 'work');
      expect(n.title, 'Release notes');
      expect(n.body, 'Done with it.');
      expect(n.bodyIsPlainText, isTrue);
      expect(n.category, same(replyReadyCategory));
      expect(n.request, isNull);
      expect(jsonDecode(notificationPayload(n)), {'t': 't1', 'p': 'work'});
    });

    test('App Lock and an empty reply stay generic', () {
      expect(note(appLock: true).body, kReplyReadyBody);
      expect(note(text: '').body, kReplyReadyBody);
      expect(note(appLock: true).category, same(replyReadyCategory));
    });

    test('a failed reply has its own words and category', () {
      final n = note(failed: true);

      expect(n.body, kReplyFailedBody);
      expect(n.category, same(replyFailedCategory));
    });

    group('with someone signed in', () {
      AttentionNotification signedIn({
        String threadId = 't1',
        bool failed = false,
        bool appLock = false,
        String? accountKey = 'acct',
        TargetPlatform platform = TargetPlatform.iOS,
      }) => replyReadyNotification(
        threadId: threadId,
        title: 'Release notes',
        text: '**Done** with it.',
        profile: 'work',
        failed: failed,
        appLock: appLock,
        accountKey: accountKey,
        platform: platform,
      );

      test('a completed reply in a chat offers Reply', () {
        final n = signedIn();

        expect(n.category, same(replyReadyActionCategory));
        expect(n.body, 'Done with it.');
        expect(n.request, isNull);
        expect(n.timeSensitive, isFalse);
        expect(jsonDecode(notificationPayload(n)), {
          't': 't1',
          'p': 'work',
          'y': 1,
          'n': 'Release notes',
          'a': accountHashFor('acct'),
        });
      });

      test('only iOS and macOS offer it', () {
        expect(
          signedIn(platform: TargetPlatform.macOS).category,
          same(replyReadyActionCategory),
        );
        final plain = note();
        for (final platform in [
          TargetPlatform.android,
          TargetPlatform.windows,
          TargetPlatform.linux,
          TargetPlatform.fuchsia,
        ]) {
          final n = signedIn(platform: platform);
          expect(n.category, same(replyReadyCategory), reason: '$platform');
          expect(n.offersReply, isFalse);
          expect(n.accountHash, isNull);
          expect(notificationPayload(n), notificationPayload(plain));
        }
      });

      test('every other case keeps the plain category and payload', () {
        for (final n in [
          signedIn(accountKey: null),
          signedIn(appLock: true),
          signedIn(failed: true),
          signedIn(threadId: ''),
        ]) {
          expect(n.category?.actions, isEmpty);
          expect(jsonDecode(notificationPayload(n)), isNot(contains('y')));
          expect(jsonDecode(notificationPayload(n)), isNot(contains('a')));
          expect(jsonDecode(notificationPayload(n)), isNot(contains('n')));
        }
        expect(signedIn(appLock: true).category, same(replyReadyCategory));
        expect(signedIn(failed: true).category, same(replyFailedCategory));
      });
    });
  });

  group('what is said', () {
    test('a finished reply carries its preview under the thread title', () {
      final n = _for(const ReplyCompleted('Done.'))!;

      expect(n.threadId, 't1');
      expect(n.title, 'Release notes');
      expect(n.body, 'Done.');
      expect(n.category?.placeholder, kReplyReadyBody);
      expect(n.category?.actions, isEmpty);
      expect(n.timeSensitive, isFalse);
    });

    test('a finished reply offers Reply only for a signed-in account', () {
      AttentionNotification? reply({
        String? accountKey,
        bool appLock = false,
        TargetPlatform platform = TargetPlatform.iOS,
        ChatEvent event = const ReplyCompleted('Done.'),
      }) => attentionFor(
        event: event,
        thread: _thread(),
        appFocused: false,
        selectedThreadId: null,
        enabled: true,
        profile: 'work',
        appLock: appLock,
        accountKey: accountKey,
        platform: platform,
      );

      expect(
        reply(accountKey: 'acct')!.category,
        same(replyReadyActionCategory),
      );
      expect(
        reply(accountKey: 'acct', platform: TargetPlatform.android)!.category,
        same(replyReadyCategory),
      );
      expect(reply()!.category, same(replyReadyCategory));
      expect(
        reply(accountKey: 'acct', appLock: true)!.category,
        same(replyReadyCategory),
      );
      expect(
        reply(
          accountKey: 'acct',
          event: const ReplyCompleted('Done.', failed: true),
        )!.category,
        same(replyFailedCategory),
      );
      expect(
        reply(
          accountKey: 'acct',
          event: const ReplyCompleted('Done.', stopped: true),
        ),
        isNull,
      );
    });

    test('App Lock keeps completed replies generic', () {
      final note = attentionFor(
        event: const ReplyCompleted('Private **reply**'),
        thread: _thread(),
        appFocused: false,
        selectedThreadId: null,
        enabled: true,
        appLock: true,
      )!;
      expect(note.body, kReplyReadyBody);
      expect(note.request, isNull);
      expect(note.timeSensitive, isFalse);
    });

    test('carries the profile it was made under', () {
      expect(
        _for(const ReplyCompleted('Done.'), profile: 'work')!.profile,
        'work',
      );
    });

    test('has no profile unless one is given', () {
      expect(_for(const ReplyCompleted('Done.'))!.profile, isNull);
    });

    test('an empty reply says it is ready', () {
      expect(_for(const ReplyCompleted(''))!.body, kReplyReadyBody);
    });

    test('a reply the user stopped is not announced', () {
      expect(_for(const ReplyCompleted('Half', stopped: true)), isNull);
    });

    test('a failed reply says so, not its error text', () {
      final n = _for(const ReplyCompleted('boom: trace', failed: true))!;

      expect(n.body, 'Reply failed');
    });

    test('an approval shows the command, with its buttons', () {
      final n = _for(const ApprovalRequested(_approval))!;

      expect(n.body, 'rm -rf build');
      expect(n.category?.id, 'hermes.request.approval.once-deny');
      expect(n.category?.placeholder, kApprovalBody);
      expect(n.request?.requestId, 'r1');
    });

    test('remembers that an approval was raised as an event', () {
      final n = _for(const ApprovalRequested(_approval, raisedAsEvent: true))!;

      expect(n.request?.raisedAsEvent, isTrue);
    });

    test('an approval without a command shows its description', () {
      const bare = ApprovalRequest(
        requestId: 'r1',
        command: ' ',
        description: 'delete files',
        choices: ['once'],
      );

      expect(_for(const ApprovalRequested(bare))!.body, 'delete files');
    });

    test('an approval without either says it waits', () {
      const bare = ApprovalRequest(
        requestId: 'r1',
        command: '',
        description: '',
        choices: ['once'],
      );

      expect(_for(const ApprovalRequested(bare))!.body, kApprovalBody);
    });

    test('a very long command is cut', () {
      final long = ApprovalRequest(
        requestId: 'r1',
        command: 'x' * 1500,
        description: '',
        choices: const ['once'],
      );

      final body = _for(ApprovalRequested(long))!.body;

      expect(body.length, kRequestBodyLength + 1);
      expect(body, endsWith('…'));
    });

    test('a clarify question shows the question, with its buttons', () {
      final n = _for(const ClarifyRequested(_question))!;

      expect(n.body, 'Which colour?');
      expect(n.category?.placeholder, kQuestionBody);
      expect(n.request?.requestId, 'r2');
    });

    test('several questions at once stay generic, without buttons', () {
      const batch = ClarifyRequest(
        requestId: 'r2',
        batch: true,
        questions: [
          ClarifyQuestion(qid: 'a', question: 'One?'),
          ClarifyQuestion(qid: 'b', question: 'Two?'),
        ],
      );

      final n = _for(const ClarifyRequested(batch))!;

      expect(n.body, kQuestionBody);
      expect(n.category?.actions, isEmpty);
      expect(n.request, isNull);
    });

    test('requests stay generic and cannot be answered under App Lock', () {
      for (final (event, body) in [
        (const ApprovalRequested(_approval) as ChatEvent, kApprovalBody),
        (const ClarifyRequested(_question) as ChatEvent, kQuestionBody),
      ]) {
        final n = attentionFor(
          event: event,
          thread: _thread(),
          appFocused: false,
          selectedThreadId: null,
          enabled: true,
          appLock: true,
        )!;

        expect(n.body, body);
        expect(n.category?.placeholder, body);
        expect(n.category?.actions, isEmpty);
        expect(n.request, isNull);
      }
    });

    test('a request the app cannot answer stays generic', () {
      final n = _for(const UnsupportedRequested(_unsupported))!;

      expect(n.body, 'Waiting for you in Pocketwing');
      expect(n.body, kNeedsYouBody);
      expect(n.category, isNull);
    });
  });

  group('grouping and urgency', () {
    test('a chat is grouped by profile and thread id together', () {
      final work = _for(const ReplyCompleted('Done.'), profile: 'work')!;
      final home = _for(const ReplyCompleted('Done.'), profile: 'home')!;
      final bare = _for(const ReplyCompleted('Done.'))!;

      expect(work.groupKey, 'chat:work/t1');
      expect(home.groupKey, isNot(work.groupKey));
      expect(bare.groupKey, isNot(work.groupKey));
    });

    test('a profile with a slash cannot pass for another chat', () {
      const tricky = AttentionNotification(
        threadId: 'b',
        profile: 'a/b',
        title: 't',
        body: 'x',
      );
      const plain = AttentionNotification(
        threadId: 'b/b',
        profile: 'a',
        title: 't',
        body: 'x',
      );

      expect(tricky.groupKey, isNot(plain.groupKey));
    });

    test('a scheduled task is grouped by profile and job id', () {
      const job = AttentionNotification.job(
        jobId: 'j1',
        profile: 'work',
        title: 'Backup',
        body: 'Done',
      );

      expect(job.groupKey, 'job:work/j1');
    });

    test('every request is time-sensitive, a reply and a task are not', () {
      for (final event in const <ChatEvent>[
        ApprovalRequested(_approval),
        ClarifyRequested(_question),
        UnsupportedRequested(_unsupported),
        VaultRequested(VaultRequest(requestId: 'r4', kind: VaultKind.unlock)),
      ]) {
        expect(_for(event)!.timeSensitive, isTrue, reason: '$event');
      }
      expect(_for(const ReplyCompleted('Done.'))!.timeSensitive, isFalse);
      expect(
        _for(const ReplyCompleted('', failed: true))!.timeSensitive,
        isFalse,
      );
      expect(
        const AttentionNotification.job(
          jobId: 'j1',
          title: 'Backup',
          body: 'Done',
        ).timeSensitive,
        isFalse,
      );
    });

    test('a request under App Lock stays time-sensitive', () {
      final n = attentionFor(
        event: const ApprovalRequested(_approval),
        thread: _thread(),
        appFocused: false,
        selectedThreadId: null,
        enabled: true,
        appLock: true,
      )!;

      expect(n.timeSensitive, isTrue);
    });
  });

  group('when it is said', () {
    const events = <ChatEvent>[
      ReplyCompleted('Done.'),
      ApprovalRequested(_approval),
      ClarifyRequested(_question),
      UnsupportedRequested(_unsupported),
    ];

    test('never while the app is focused on that thread', () {
      for (final event in events) {
        expect(_for(event, focused: true, selected: 't1'), isNull);
      }
    });

    test('when the app is focused on another thread', () {
      for (final event in events) {
        expect(_for(event, focused: true, selected: 't2'), isNotNull);
      }
    });

    test('when the app is focused and no thread is selected', () {
      expect(_for(events.first, focused: true, selected: null), isNotNull);
    });

    test('when the app is not focused, even on the selected thread', () {
      for (final event in events) {
        expect(_for(event, focused: false, selected: 't1'), isNotNull);
      }
    });

    test('never when notifications are off', () {
      for (final event in events) {
        expect(_for(event, enabled: false), isNull);
      }
    });

    test('not for events that are not worth an alert', () {
      const quiet = <ChatEvent>[
        ReplyStarted(),
        ReplyDelta('x'),
        ToolStarted(name: 'shell'),
        ToolFinished(name: 'shell'),
        ThreadTitled('New title'),
        ThreadBound('t9'),
        InputRequestExpired('r1'),
      ];
      for (final event in quiet) {
        expect(_for(event), isNull);
      }
    });
  });
}
