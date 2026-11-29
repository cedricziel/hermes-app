import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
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
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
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

  testWidgets('a long refusal stays readable at three times the text size', (
    tester,
  ) async {
    final reason = List.filled(
      12,
      'The dashboard refused this name because it carries no profile identity '
      'file and that directory may still hold files.',
    ).join(' ');
    await _createFailing(
      tester,
      _refused({'detail': reason}),
      size: const Size(390, 844),
      textScale: 3,
    );

    // No cut-off: the dialog scrolls instead of overflowing.
    expect(tester.takeException(), isNull);
    final scrollable = find
        .descendant(
          of: find.byType(AppAlertDialog),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));
    // The end of the reason is reachable, not cut off.
    await tester.fling(scrollable, const Offset(0, -4000), 4000);
    await tester.pumpAndSettle();
    expect(position.pixels, position.maxScrollExtent);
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
