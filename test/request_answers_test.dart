import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/background/headless_hermes.dart';
import 'package:hermes_app/src/models/hermes_session.dart';
import 'package:hermes_app/src/telemetry/telemetry.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/notifications/attention_policy.dart';
import 'package:hermes_app/src/notifications/local_notification_service.dart';
import 'package:hermes_app/src/notifications/notification_service.dart';
import 'package:hermes_app/src/notifications/request_answers.dart';
import 'package:hermes_app/src/notifications/request_notifications.dart';

import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fake_chat_transport.dart';
import 'support/fake_hermes_server.dart';
import 'support/fake_device_authenticator.dart';
import 'support/memory_token_store.dart';
import 'support/recording_tracer.dart';
import 'support/fake_notification_service.dart';

const _approval = NotificationAnswer(
  target: NotificationTarget(threadId: 's1', profile: 'work'),
  title: 'Cleanup',
  request: PendingRequest(requestId: 'r1', kind: PendingRequestKind.approval),
  answer: ApprovalChoiceAnswer('once'),
);

/// The payload of an approval notification for s1 in work, titled Cleanup.
String _payload() => notificationPayload(
  attentionFor(
    event: const ApprovalRequested(
      ApprovalRequest(
        requestId: 'r1',
        command: 'rm -rf build',
        description: '',
        choices: ['once', 'deny'],
      ),
    ),
    thread: ChatThread(id: 's1', title: 'Cleanup', updatedAt: DateTime(2026)),
    appFocused: false,
    selectedThreadId: null,
    enabled: true,
    profile: 'work',
  )!,
);

NotificationResponse _action(String actionId) => NotificationResponse(
  notificationResponseType: NotificationResponseType.selectedNotificationAction,
  payload: _payload(),
  actionId: actionId,
);

void main() {
  late FakeChatTransport transport;
  late FakeNotificationService notifications;
  late List<(String, Map<String, Object>)> logged;
  late RequestAnswerSender sender;
  var signedOut = false;

  setUp(() {
    transport = FakeChatTransport();
    notifications = FakeNotificationService();
    logged = [];
    signedOut = false;
    sender = RequestAnswerSender(
      transport: () => signedOut ? null : transport,
      notifications: notifications,
      events: () =>
          (name, [attributes = const {}]) => logged.add((name, attributes)),
    );
  });

  group('sending an answer', () {
    test('answers the request on a transport of its own', () async {
      final outcome = await sender.send(_approval);

      expect(outcome, AnswerOutcome.ok);
      final (id, answer, profile) = transport.openAnswers.single;
      expect(id, 'r1');
      expect((answer as ApprovalChoiceAnswer).choice, 'once');
      expect(profile, 'work');
      expect(transport.openAnswerThreads.single, 's1');
      expect(transport.openAnswerEvents.single, isFalse);
      expect(transport.closed, isTrue);
      expect(notifications.shown, isEmpty);
    });

    test('says so when the request is gone', () async {
      transport.accepts = false;

      final outcome = await sender.send(_approval);

      expect(outcome, AnswerOutcome.expired);
      final shown = notifications.shown.single;
      expect(shown.body, kAnswerFailedBody);
      expect(shown.title, 'Cleanup');
      expect(shown.threadId, 's1');
      expect(shown.profile, 'work');
      expect(shown.category, isNull);
    });

    test('says so when the call fails', () async {
      transport.answerError = Exception('socket closed');

      expect(await sender.send(_approval), AnswerOutcome.failed);
      expect(notifications.shown.single.body, kAnswerFailedBody);
    });

    test('says so when nobody is signed in', () async {
      signedOut = true;

      expect(await sender.send(_approval), AnswerOutcome.signedOut);
      expect(notifications.shown.single.body, kAnswerFailedBody);
    });

    test('logs the kind, outcome and route only', () async {
      transport.accepts = false;

      await sender.send(_approval, route: 'background');

      final (name, attributes) = logged.single;
      expect(name, 'notification.answer');
      expect(attributes, {
        'kind': 'approval',
        'outcome': 'expired',
        'route': 'background',
      });
    });
  });

  test('passes on how the request was raised and when to give up', () async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));

    await sender.send(
      const NotificationAnswer(
        target: NotificationTarget(threadId: 's1'),
        title: 'Cleanup',
        request: PendingRequest(
          requestId: 'r1',
          kind: PendingRequestKind.approval,
          raisedAsEvent: true,
        ),
        answer: ApprovalChoiceAnswer('once'),
      ),
      deadline: deadline,
    );

    expect(transport.openAnswerEvents.single, isTrue);
    expect(
      transport.openAnswerDeadlines.single!.isBefore(deadline),
      isTrue,
      reason: 'it stops sending in time to post the follow-up',
    );
  });

  test(
    'answers nothing while App Lock is on and says to open Pocketwing',
    () async {
      sender = RequestAnswerSender(
        transport: () => transport,
        notifications: notifications,
        locked: () async => true,
      );

      final outcome = await sender.send(_approval);

      expect(outcome, AnswerOutcome.locked);
      expect(transport.openAnswers, isEmpty);
      expect(notifications.shown.single.body, kOpenToAnswerBody);
    },
  );

  test('gives up in time to post the follow-up before the deadline', () async {
    transport.openAnswerGate = Completer<void>();
    sender = RequestAnswerSender(
      transport: () => transport,
      notifications: notifications,
      followUpMargin: const Duration(milliseconds: 10),
    );

    final outcome = await sender.send(
      _approval,
      deadline: DateTime.now().add(const Duration(milliseconds: 60)),
    );

    expect(outcome, AnswerOutcome.failed);
    expect(notifications.shown.single.body, kAnswerFailedBody);
  });

  test('reads when the Runner got the button and the task it began', () {
    final handover = handoverOf('{"t":"s1","_at":1000,"_task":7}');

    expect(handover.receivedAt, DateTime.fromMillisecondsSinceEpoch(1000));
    expect(handover.task, 7);
    expect(handoverOf('s1').task, isNull);
    expect(handoverOf(null).receivedAt, isNull);
  });

  group('routing a background action', () {
    test('hands it to the running app, which sends it', () async {
      final app = RequestAnswers(sender)..start();
      addTearDown(app.dispose);
      var alone = 0;

      final outcome = await routeAnswer(
        _action(kDenyAction),
        unanswered: (_) async {},
        alone: (_, _) async {
          alone++;
          return AnswerOutcome.ok;
        },
      );

      expect(outcome, AnswerOutcome.ok);
      expect(alone, 0);
      final (_, answer, _) = transport.openAnswers.single;
      expect((answer as ApprovalChoiceAnswer).choice, 'deny');
    });

    test('answers alone at once with no wait for a port', () async {
      var alone = 0;
      final watch = Stopwatch()..start();

      await routeAnswer(
        _action(kDenyAction),
        unanswered: (_) async {},
        pollFor: Duration.zero,
        lookup: () => null,
        alone: (_, _) async {
          alone++;
          return AnswerOutcome.ok;
        },
      );

      expect(alone, 1);
      expect(watch.elapsedMilliseconds, lessThan(150));
    });

    test("waits a moment for the app's port to appear", () async {
      final app = RequestAnswers(sender)..start();
      addTearDown(app.dispose);
      var lookups = 0;

      final outcome = await routeAnswer(
        _action(kAllowOnceAction),
        lookup: () => ++lookups < 3
            ? null
            : IsolateNameServer.lookupPortByName(kRequestAnswersPort),
        unanswered: (_) async {},
        alone: (_, _) async => AnswerOutcome.failed,
        pollEvery: const Duration(milliseconds: 5),
      );

      expect(outcome, AnswerOutcome.ok);
      expect(transport.openAnswers, hasLength(1));
    });

    test('answers alone when no app is running', () async {
      NotificationAnswer? sent;

      final outcome = await routeAnswer(
        _action(kAllowOnceAction),
        lookup: () => null,
        unanswered: (_) async {},
        alone: (answer, _) async {
          sent = answer;
          return AnswerOutcome.expired;
        },
        pollFor: const Duration(milliseconds: 20),
        pollEvery: const Duration(milliseconds: 5),
      );

      expect(outcome, AnswerOutcome.expired);
      expect(sent!.request.requestId, 'r1');
      expect(sent!.target.profile, 'work');
    });

    test('answers alone when a port is left but nobody takes it', () async {
      final stale = ReceivePort();
      addTearDown(stale.close);
      var alone = 0;

      await routeAnswer(
        _action(kAllowOnceAction),
        lookup: () => stale.sendPort,
        unanswered: (_) async {},
        alone: (_, _) async {
          alone++;
          return AnswerOutcome.ok;
        },
        takeTimeout: const Duration(milliseconds: 20),
      );

      expect(alone, 1);
    });

    test('an offer that comes too late is never confirmed', () async {
      final app = ReceivePort();
      addTearDown(app.close);
      final confirmed = <Object?>[];
      app.listen((message) async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final confirm = ReceivePort();
        confirm.listen(confirmed.add);
        ((message as List).last as SendPort).send(['offer', confirm.sendPort]);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        confirm.close();
      });
      var alone = 0;

      await routeAnswer(
        _action(kAllowOnceAction),
        lookup: () => app.sendPort,
        unanswered: (_) async {},
        alone: (_, _) async {
          alone++;
          return AnswerOutcome.ok;
        },
        takeTimeout: const Duration(milliseconds: 10),
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(alone, 1);
      expect(confirmed, isEmpty);
    });

    test('tells the user when the app took the answer but never said how '
        'it went', () async {
      final app = ReceivePort();
      addTearDown(app.close);
      app.listen((message) {
        final confirm = ReceivePort();
        addTearDown(confirm.close);
        ((message as List).last as SendPort).send(['offer', confirm.sendPort]);
      });
      NotificationAnswer? told;

      final outcome = await routeAnswer(
        _action(kAllowOnceAction),
        lookup: () => app.sendPort,
        alone: (_, _) async => AnswerOutcome.ok,
        unanswered: (answer) async => told = answer,
        deadline: DateTime.now().add(const Duration(milliseconds: 20)),
        reportGrace: Duration.zero,
      );

      expect(outcome, AnswerOutcome.failed);
      expect(told?.title, 'Cleanup');
    });

    test('the app waits for the confirmation until the deadline', () async {
      final app = RequestAnswers(sender)..start();
      addTearDown(app.dispose);
      final port = IsolateNameServer.lookupPortByName(kRequestAnswersPort)!;
      final reply = ReceivePort();
      addTearDown(reply.close);
      final replies = StreamIterator(reply);

      port.send([
        _payload(),
        kAllowOnceAction,
        null,
        DateTime.now().add(const Duration(seconds: 10)).millisecondsSinceEpoch,
        reply.sendPort,
      ]);
      await replies.moveNext();
      // Longer than the old two seconds a slow confirmation could miss.
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      ((replies.current as List).last as SendPort).send('go');
      await replies.moveNext();

      expect(replies.current, 'ok');
      expect(transport.openAnswers, hasLength(1));
    });

    test('leaves the follow-up to the app once it took the answer', () async {
      final app = ReceivePort();
      addTearDown(app.close);
      app.listen((message) {
        final confirm = ReceivePort();
        addTearDown(confirm.close);
        ((message as List).last as SendPort).send(['offer', confirm.sendPort]);
      });
      var alone = 0;

      final outcome = await routeAnswer(
        _action(kAllowOnceAction),
        lookup: () => app.sendPort,
        unanswered: (_) async {},
        alone: (_, _) async {
          alone++;
          return AnswerOutcome.ok;
        },
        deadline: DateTime.now().add(const Duration(milliseconds: 20)),
        reportGrace: Duration.zero,
      );

      expect(outcome, AnswerOutcome.failed);
      expect(alone, 0);
    });

    test('does nothing for a button that answers nothing', () async {
      var alone = 0;

      await routeAnswer(
        _action(kOpenAction),
        lookup: () => null,
        unanswered: (_) async {},
        alone: (_, _) async {
          alone++;
          return AnswerOutcome.ok;
        },
      );

      expect(alone, 0);
    });
  });

  group('App Lock before its setting has loaded', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    test('is waited for, so an answer at startup is not refused', () async {
      final lock = AppLockController(authenticator: FakeDeviceAuthenticator());
      addTearDown(lock.dispose);

      final on = appLockOnNow(lock);
      await lock.load();

      expect(await on, isFalse);
    });

    test('is read from the saved setting when it does not load', () async {
      final lock = AppLockController(authenticator: FakeDeviceAuthenticator());
      addTearDown(lock.dispose);

      expect(
        await appLockOnNow(lock, wait: const Duration(milliseconds: 10)),
        isFalse,
      );
    });
  });

  group('answering alone', () {
    late FakeHermesServer server;
    late MemoryTokenStore store;
    late RecordingTracer tracer;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            kSavedServerUrlKey: 'http://hermes.test',
          });
      server = FakeHermesServer()
        ..on('GET', '/api/status', {'auth_required': true});
      store = MemoryTokenStore(
        const HermesSession(
          accessToken: 'access',
          refreshToken: 'refresh',
          expiresAt: 4102444800,
          provider: 'basic',
          userId: 'u1',
          serverUrl: 'http://hermes.test',
          mintedAt: 1000,
        ),
      );
      tracer = RecordingTracer();
    });

    LoneAnswerer lone() => LoneAnswerer(
      transportFor: (_) => transport,
      notifications: notifications,
      deps: HeadlessDeps(
        tokenStore: store,
        prefs: SharedPreferencesAsync(),
        devServerUrl: '',
        adapter: server,
        telemetry: (attributes) => ConnectionTelemetry(tracer: tracer),
      ),
    );

    test(
      'two answers at once go one at a time, each connected afresh',
      () async {
        final answerer = lone();
        final gate = transport.openAnswerGate = Completer<void>();
        final deadline = DateTime.now().add(const Duration(seconds: 5));

        final first = answerer.answer(_approval, deadline);
        final second = answerer.answer(_approval, deadline);
        await pumpEventQueue();
        expect(transport.openAnswers, hasLength(1));
        gate.complete();

        expect(await first, AnswerOutcome.ok);
        expect(await second, AnswerOutcome.ok);
        expect(transport.openAnswers, hasLength(2));
        expect(server.requestsTo('GET', '/api/status'), hasLength(2));
      },
    );

    test('runs as the answer_request task of the headless runtime', () async {
      await lone().answer(
        _approval,
        DateTime.now().add(const Duration(seconds: 5)),
      );

      final span = tracer.spans.single;
      expect(span.name, 'background.task');
      expect(span.attributes, containsPair('task', 'answer_request'));
    });

    test('tells the user to open the app when nobody is signed in', () async {
      store.session = null;

      final outcome = await lone().answer(
        _approval,
        DateTime.now().add(const Duration(seconds: 5)),
      );

      expect(outcome, AnswerOutcome.signedOut);
      expect(transport.openAnswers, isEmpty);
      expect(notifications.shown.single.body, kAnswerFailedBody);
    });

    test('tells the user to open the app when storage is locked', () async {
      store.unreadable = true;

      final outcome = await lone().answer(
        _approval,
        DateTime.now().add(const Duration(seconds: 5)),
      );

      expect(outcome, AnswerOutcome.failed);
      expect(transport.openAnswers, isEmpty);
      expect(notifications.shown.single.body, kAnswerFailedBody);
    });

    test('tells the user to open the app when the server is down', () async {
      server.on('GET', '/api/status', {}, status: 503);

      final outcome = await lone().answer(
        _approval,
        DateTime.now().add(const Duration(seconds: 5)),
      );

      expect(outcome, AnswerOutcome.failed);
      expect(notifications.shown.single.body, kAnswerFailedBody);
    });

    test(
      'checks App Lock before it connects to a server that is down',
      () async {
        server.on('GET', '/api/status', {}, status: 503);

        final outcome = await LoneAnswerer(
          transportFor: (_) => transport,
          notifications: notifications,
          locked: () async => true,
          deps: HeadlessDeps(
            tokenStore: store,
            prefs: SharedPreferencesAsync(),
            devServerUrl: '',
            adapter: server,
          ),
        ).answer(_approval, DateTime.now().add(const Duration(seconds: 5)));

        expect(outcome, AnswerOutcome.locked);
        expect(server.requests, isEmpty);
        expect(notifications.shown.single.body, kOpenToAnswerBody);
      },
    );

    test('does not answer past App Lock, nor tell twice', () async {
      final outcome = await LoneAnswerer(
        transportFor: (_) => transport,
        notifications: notifications,
        locked: () async => true,
        deps: HeadlessDeps(
          tokenStore: store,
          prefs: SharedPreferencesAsync(),
          devServerUrl: '',
          adapter: server,
        ),
      ).answer(_approval, DateTime.now().add(const Duration(seconds: 5)));

      expect(outcome, AnswerOutcome.locked);
      expect(transport.openAnswers, isEmpty);
      expect(notifications.shown.single.body, kOpenToAnswerBody);
    });
  });

  group('the running app', () {
    test('withdraws answerable notifications when App Lock goes on', () async {
      final lock = ValueNotifier(false);
      addTearDown(lock.dispose);
      final answers = RequestAnswers(
        sender,
        service: notifications,
        appLock: lock,
      )..start();
      addTearDown(answers.dispose);

      lock.value = true;
      await pumpEventQueue();
      lock.value = true;
      lock.value = false;
      await pumpEventQueue();

      expect(notifications.withdrawals, 1);
    });

    test('forgets the question categories when the user signs out', () async {
      final signedOut = StreamController<void>();
      addTearDown(signedOut.close);
      var forgotten = 0;
      final answers = RequestAnswers(
        sender,
        signedOut: signedOut.stream,
        forgetCategories: () async => forgotten++,
      )..start();
      addTearDown(answers.dispose);

      signedOut.add(null);
      await pumpEventQueue();

      expect(forgotten, 1);
    });

    test(
      'withdraws answerable and replyable notifications on sign-out',
      () async {
        final signedOut = StreamController<void>();
        addTearDown(signedOut.close);
        final answers = RequestAnswers(
          sender,
          service: notifications,
          signedOut: signedOut.stream,
          forgetCategories: () async {},
        )..start();
        addTearDown(answers.dispose);

        signedOut.add(null);
        await pumpEventQueue();

        expect(notifications.withdrawals, 1);
      },
    );

    test('sends what its notification service reports', () async {
      final answers = RequestAnswers(sender, service: notifications)..start();
      addTearDown(answers.dispose);

      notifications.answer(_approval);
      await pumpEventQueue();

      expect(transport.openAnswers.single.$1, 'r1');
    });
  });
}
