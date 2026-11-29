import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/profiles/profile_create_unconfirmed.dart';
import 'package:hermes_app/src/profiles/widgets/new_profile_dialog.dart';
import 'package:hermes_app/src/widgets/adaptive_dialog.dart';

RequestOptions _request() => RequestOptions(path: '/api/profiles');

DioException _refused(Object? data, {int status = 400}) => DioException(
  requestOptions: _request(),
  type: DioExceptionType.badResponse,
  response: Response<Object?>(
    requestOptions: _request(),
    statusCode: status,
    data: data,
  ),
);

/// Opens the new-profile dialog, names the profile `writer` and creates it
/// with a [failure], then settles on what the failure left on screen.
Future<void> _createFailing(
  WidgetTester tester,
  Exception failure, {
  Size size = const Size(800, 600),
  double textScale = 1,
  TargetPlatform platform = TargetPlatform.android,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
        theme: ThemeData(platform: platform),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => createProfile(
                context,
                (name, {description}) async => throw failure,
              ),
              child: const Text('New'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('New'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
  await tester.pump();
  await tester.tap(find.text('Create'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the server refusal is shown in its own words', (tester) async {
    const reason =
        "Profile name 'test' is reserved — it collides with either the "
        'Hermes installation itself or a common system binary. Pick a '
        'different name.';
    await _createFailing(tester, _refused({'detail': reason}));

    expect(find.text('Could not create the profile'), findsOneWidget);
    expect(find.text(reason), findsOneWidget);
  });

  testWidgets('a validation row says what the field needs', (tester) async {
    await _createFailing(
      tester,
      _refused({
        'detail': [
          {
            'loc': ['body', 'name'],
            'msg': 'String should have at most 64 characters',
          },
        ],
      }, status: 422),
    );

    expect(
      find.text('String should have at most 64 characters'),
      findsOneWidget,
    );
  });

  testWidgets('a long refusal is shown whole, and its end is reachable', (
    tester,
  ) async {
    final reason =
        '${List.filled(6, 'The dashboard could not carry this name over '
        'because that directory carries no profile identity file and '
        'may still hold files. ').join()}'
        'Every file in that folder stays where it is.';
    await _createFailing(
      tester,
      _refused({'detail': reason}),
      size: const Size(390, 844),
      textScale: 3,
    );

    // No cut-off on the way in, and no overflow on screen.
    expect(tester.takeException(), isNull);
    expect(find.text(reason), findsOneWidget);
    final scrollable = find
        .descendant(
          of: find.byType(AppAlertDialog),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.drag(scrollable, Offset(0, -position.maxScrollExtent));
    await tester.pumpAndSettle();
    expect(position.pixels, moreOrLessEquals(position.maxScrollExtent));

    // The reason's last line sits inside the dialog, not clipped away.
    final text = tester.getRect(find.text(reason));
    final dialog = tester.getRect(find.byType(AppAlertDialog));
    expect(text.bottom, lessThanOrEqualTo(dialog.bottom));
    expect(text.bottom, greaterThan(dialog.top));
  });

  testWidgets('a create that answers after its screen is gone says nothing', (
    tester,
  ) async {
    final answer = Completer<Exception>();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => createProfile(
                context,
                (name, {description}) =>
                    answer.future.then<void>((e) => throw e),
              ),
              child: const Text('New'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pump();
    // The screen that asked is replaced while the create is still out; the
    // failed answer lands mid-transition, with that route still mounted.
    navigator.currentState!.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('another screen')),
      ),
    );
    await tester.pump();

    answer.complete(
      _refused({'detail': 'Traceback (most recent call last):'}, status: 500),
    );
    await tester.pumpAndSettle();

    expect(find.text('another screen'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AppAlertDialog), findsNothing);
  });

  testWidgets('Return closes the refusal on a Mac, before any focus move', (
    tester,
  ) async {
    await _createFailing(
      tester,
      _refused({'detail': 'That name is reserved.'}),
      platform: TargetPlatform.macOS,
    );
    expect(find.byType(AppAlertDialog), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(AppAlertDialog), findsNothing);
  });

  testWidgets('a bug thrown by the create reaches the crash reporter', (
    tester,
  ) async {
    final previous = FlutterError.onError;
    final reported = <FlutterErrorDetails>[];
    FlutterError.onError = (details) {
      reported.add(details);
      previous?.call(details);
    };
    addTearDown(() => FlutterError.onError = previous);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => createProfile(
                context,
                (name, {description}) async =>
                    throw StateError('the caller passed a broken name'),
              ),
              child: const Text('New'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(reported, hasLength(1));
    expect(reported.single.exception, isStateError);
    expect(find.text('Could not create the profile.'), findsOneWidget);
    // Read it back so the forwarded report does not fail the test silently.
    expect(tester.takeException(), isStateError);
  });

  testWidgets('an unacknowledged create says it could not confirm', (
    tester,
  ) async {
    await _createFailing(tester, const ProfileCreateUnconfirmed());

    expect(
      find.text(
        "Couldn't confirm the profile was created. Check the profile list.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('a 5xx answer names its status', (tester) async {
    await _createFailing(
      tester,
      _refused({'detail': 'Traceback (most recent call last):'}, status: 500),
    );

    // A 5xx detail is an unhandled error, not a reason to show.
    expect(
      find.text('Could not create the profile: the server answered 500.'),
      findsOneWidget,
    );
    expect(find.text('Traceback (most recent call last):'), findsNothing);
  });

  testWidgets('a request that never answered is not called a failure', (
    tester,
  ) async {
    await _createFailing(
      tester,
      DioException(
        requestOptions: _request(),
        type: DioExceptionType.connectionError,
      ),
    );

    expect(
      find.text(
        "Couldn't confirm the profile was created. Check the profile list.",
      ),
      findsOneWidget,
    );
  });
}
