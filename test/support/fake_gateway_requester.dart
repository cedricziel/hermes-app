import 'dart:async';

import 'package:hermes_app/src/chat/chat_transport.dart';

/// A gateway RPC the test drives: every `request` is recorded and answered by
/// [answer]. The connection-bound variants are not part of what the Usage page
/// reads and throw if something starts calling them.
class FakeGatewayRequester implements GatewayRequester {
  FakeGatewayRequester(this.answer);

  FutureOr<Map<String, Object?>> Function(
    String method,
    Map<String, Object?> params,
  )
  answer;

  final calls = <(String, Map<String, Object?>)>[];

  Iterable<(String, Map<String, Object?>)> callsTo(String method) =>
      calls.where((c) => c.$1 == method);

  @override
  Future<Map<String, Object?>> request(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    calls.add((method, params));
    return answer(method, params);
  }

  @override
  Future<Map<String, Object?>> requestKeepingConnection(
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  }) => throw UnimplementedError('$method does not use a kept connection');

  @override
  Future<(Map<String, Object?>, Object)> requestKeepingConnectionOnClient(
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  }) => throw UnimplementedError('$method does not use a kept connection');

  @override
  Future<Map<String, Object?>> requestOn(
    Object connection,
    String method,
    Map<String, Object?> params, {
    required Duration timeout,
  }) => throw UnimplementedError('$method does not use a connection');
}
