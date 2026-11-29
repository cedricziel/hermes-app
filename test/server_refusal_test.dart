import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/api/server_refusal.dart';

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

void main() {
  test('a 4xx detail sentence is the reason', () {
    expect(
      serverRefusalDetail(_refused({'detail': "'test' is reserved."})),
      "'test' is reserved.",
    );
  });

  test("a 4xx validation list's first message is the reason", () {
    expect(
      serverRefusalDetail(
        _refused({
          'detail': [
            {
              'loc': ['body', 'name'],
              'msg': 'String should have at most 64 characters',
            },
            {
              'loc': ['body', 'mcp_servers'],
              'msg': 'Input should be a list',
            },
          ],
        }, status: 422),
      ),
      'String should have at most 64 characters',
    );
  });

  test('a short plain-text answer is the reason on one line', () {
    expect(
      serverRefusalDetail(_refused('  Not Found\n', status: 404)),
      'Not Found',
    );
  });

  test("a 5xx detail is not shown: it is an unhandled error", () {
    expect(
      serverRefusalDetail(_refused({'detail': 'Traceback…'}, status: 500)),
      isNull,
    );
  });

  test('a proxy error page is not a reason, even on a 4xx', () {
    expect(
      serverRefusalDetail(
        _refused('<html><body>Bad Request</body></html>', status: 400),
      ),
      isNull,
    );
  });

  test('an empty answer and no answer at all have no reason', () {
    expect(serverRefusalDetail(_refused(null)), isNull);
    expect(serverRefusalDetail(_refused({'detail': '   '})), isNull);
    expect(
      serverRefusalDetail(
        DioException(
          requestOptions: _request(),
          type: DioExceptionType.connectionError,
        ),
      ),
      isNull,
    );
    expect(serverRefusalDetail(StateError('not a request failure')), isNull);
  });

  test('a structured reason keeps its own spacing', () {
    // A server names a directory that has two spaces in it.
    const reason = "Cannot create profile 'x': /home/me/Team  A exists.";
    expect(serverRefusalDetail(_refused({'detail': reason})), reason);
  });

  test('a structured reason is kept whole, past the cut limit', () {
    final reason = '${'x' * 400} Every file stays where it is.';
    expect(serverRefusalDetail(_refused({'detail': reason})), reason);
  });

  test('a cut never splits an emoji', () {
    // 299 characters, then an emoji that straddles the 300th code unit.
    final body = '${'x' * 299}😀 tail';
    final reason = serverRefusalDetail(_refused(body), limit: 300);

    expect(reason, isNotNull);
    expect(reason!.endsWith('…'), isTrue);
    // A lone surrogate would make the whole span unrenderable.
    for (final unit in reason.codeUnits) {
      expect(unit, isNot(inInclusiveRange(0xD800, 0xDFFF)));
    }
    expect(reason.length, lessThanOrEqualTo(301));
  });

  test('an untyped body is cut and marked', () {
    expect(serverRefusalDetail(_refused('x' * 400), limit: 10), '${'x' * 10}…');
  });
}
