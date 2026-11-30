import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        debugDefaultTargetPlatformOverride,
        defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/api/session_source.dart';
import 'package:hermes_app/src/chat/gateway/hermes_gateway_transport.dart';

import '../support/fake_gateway.dart';

void main() {
  test('desktop platforms use the desktop surface', () {
    for (final platform in [
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      expect(gatewaySessionSourceFor(platform), desktopGatewaySessionSource);
    }
  });

  test('mobile platforms keep the app label', () {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      expect(gatewaySessionSourceFor(platform), gatewaySessionSource);
    }
  });

  test('the current platform is used when none is given', () {
    expect(
      gatewaySessionSourceFor(),
      gatewaySessionSourceFor(defaultTargetPlatform),
    );
  });

  test('create and resume carry the desktop source', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final gateway = FakeGateway();
    final transport = HermesGatewayTransport(connect: gateway.connect);
    addTearDown(transport.close);
    gateway.turn = (g, sid) {
      g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
    };

    await transport.send(text: 'hi').toList();

    expect(
      gateway.requestOf('session.create')['params'],
      containsPair('source', 'desktop'),
    );
    expect(transport.runtimeSessionOf('stored-1'), 'rt-1');

    await transport.send(text: 'again', threadId: 'stored-1').toList();

    expect(
      gateway.requestOf('session.resume')['params'],
      containsPair('source', 'desktop'),
    );
  });
}
