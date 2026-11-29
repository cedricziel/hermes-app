import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/profiles/widgets/new_profile_dialog.dart';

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
/// with a [failure], then settles on the snack bar it left behind.
Future<void> _createFailing(WidgetTester tester, Exception failure) async {
  await tester.pumpWidget(
    MaterialApp(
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
  );
  await tester.tap(find.text('New'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
  await tester.pump();
  await tester.tap(find.text('Create'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the server refusal is the message, in its own words', (
    tester,
  ) async {
    await _createFailing(
      tester,
      _refused({
        'detail':
            "Profile name 'test' is reserved — it collides with either the "
            'Hermes installation itself or a common system binary. Pick a '
            'different name.',
      }),
    );

    expect(
      find.text(
        "Profile name 'test' is reserved — it collides with either the "
        'Hermes installation itself or a common system binary. Pick a '
        'different name.',
      ),
      findsOneWidget,
    );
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

  testWidgets('a 5xx answer names its status', (tester) async {
    await _createFailing(
      tester,
      _refused({'detail': 'Traceback (most recent call last):'}, status: 500),
    );

    expect(
      find.text('Could not create the profile: the server answered 500.'),
      findsOneWidget,
    );
  });

  testWidgets('an unanswered request says so', (tester) async {
    await _createFailing(
      tester,
      DioException(
        requestOptions: _request(),
        type: DioExceptionType.connectionError,
      ),
    );

    expect(
      find.text('Could not create the profile: the server did not answer.'),
      findsOneWidget,
    );
  });
}
