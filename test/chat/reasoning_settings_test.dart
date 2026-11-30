import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_otel/flutter_otel.dart' show BreadcrumbTrail;
import 'package:hermes_app/src/chat/reasoning_settings.dart';
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/unreadable_prefs.dart';

void main() {
  late SharedPreferencesAsync prefs;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    prefs = SharedPreferencesAsync();
  });

  test('streams until told otherwise, and says when it knows', () async {
    final settings = ReasoningSettings(prefs: prefs);
    expect(settings.enabled, isTrue);
    expect(settings.loaded, isFalse);

    await settings.load();

    expect(settings.enabled, isTrue);
    expect(settings.loaded, isTrue);
  });

  test('keeps a saved opt-out across launches', () async {
    await ReasoningSettings(prefs: prefs).setEnabled(false);

    final next = ReasoningSettings(prefs: prefs);
    await next.load();

    expect(next.enabled, isFalse);
  });

  test('a fresh install saves nothing until the user picks', () async {
    await ReasoningSettings(prefs: prefs).load();

    expect(await prefs.getBool('hermes.chat.stream_reasoning'), isNull);
  });

  test('an unreadable store falls back to streaming, and reports', () async {
    SharedPreferencesAsyncPlatform.instance = UnreadablePrefs();
    final settings = ReasoningSettings(prefs: SharedPreferencesAsync());

    final reported = await reportedErrors(settings.load);

    expect(settings.loaded, isTrue);
    expect(settings.enabled, isTrue);
    expect(reported.single.exception, isA<PlatformException>());
  });

  test('a change made while loading wins over the saved value', () async {
    await prefs.setBool('hermes.chat.stream_reasoning', false);
    final settings = ReasoningSettings(prefs: prefs);

    final loading = settings.load();
    await settings.setEnabled(true);
    await loading;

    expect(settings.enabled, isTrue);
  });

  test('notifies listeners and leaves a breadcrumb for each change', () async {
    final trail = BreadcrumbTrail();
    final settings = ReasoningSettings(
      prefs: prefs,
      breadcrumbs: Breadcrumbs.of(trail),
    );
    var notified = 0;
    settings.addListener(() => notified++);

    await settings.setEnabled(false);
    await settings.setEnabled(false);
    await settings.setEnabled(true);

    expect(notified, 2);
    expect(
      [for (final c in trail.recent) '${c.name} ${c.attributes}'],
      [
        'chat.reasoning.toggled {enabled: false}',
        'chat.reasoning.toggled {enabled: true}',
      ],
    );
  });

  test('a send reads the saved choice, even before a load', () async {
    await prefs.setBool('hermes.chat.stream_reasoning', false);
    final settings = ReasoningSettings(prefs: prefs);

    expect(settings.loaded, isFalse);
    expect(await settings.streamChoice(), isFalse);
    expect(settings.enabled, isTrue);
  });

  test('a send with nothing saved falls back to the switch', () async {
    final settings = ReasoningSettings(prefs: prefs);
    await settings.load();
    await settings.setEnabled(false);

    expect(await settings.streamChoice(), isFalse);
  });

  test('a send reads a choice another window saved', () async {
    final settings = ReasoningSettings(prefs: prefs);
    await settings.load();
    expect(await settings.streamChoice(), isTrue);

    await prefs.setBool('hermes.chat.stream_reasoning', false);

    expect(await settings.streamChoice(), isFalse);
  });

  test('an unreadable store keeps a send on the default', () async {
    SharedPreferencesAsyncPlatform.instance = UnreadablePrefs();
    final settings = ReasoningSettings(prefs: SharedPreferencesAsync());

    final reported = await reportedErrors(() async {
      await settings.streamChoice();
    });

    expect(reported.single.exception, isA<PlatformException>());
    expect(await settings.streamChoice(), isTrue);
  });
}
