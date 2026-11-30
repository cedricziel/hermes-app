import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_api/hermes_api.dart'
    show
        CredentialPoolAdd,
        CronJobCreate,
        CustomEndpointUpdate,
        EnvVarUpdate,
        MCPCatalogInstall,
        MCPServerCreate,
        MoaConfigPayload,
        ProfileCreate,
        RawConfigUpdate,
        SessionRename,
        TTSSpeakRequest;
import 'package:hermes_app/src/api/hermes_api_client.dart';
import 'package:hermes_app/src/api/uninitialized_store.dart';
import 'package:hermes_app/src/bot_screen/bot_screen_models.dart';
import 'package:hermes_app/src/bot_screen/bot_screen_repository.dart';
import 'package:hermes_app/src/memory/memory_decisions.dart';
import 'package:hermes_app/src/memory/memory_proposal_session.dart';
import 'package:hermes_app/src/memory/memory_proposals.dart';
import 'package:hermes_app/src/memory/memory_proposals_repository.dart';
import 'package:hermes_app/src/memory/memory_usage.dart';
import 'package:hermes_app/src/messaging/hermes_messaging_repository.dart';
import 'package:hermes_app/src/messaging/whatsapp/whatsapp_pairing.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/checkpoints/checkpoint_models.dart';
import 'package:hermes_app/src/chat/context/context_models.dart';
import 'package:hermes_app/src/chat/gateway/gateway_connection.dart';
import 'package:hermes_app/src/chat/subagents/agent_models.dart';
import 'package:hermes_app/src/chat/subagents/process_models.dart';
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/chat/gateway/hermes_gateway_transport.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/chat/media/media_source.dart';
import 'package:hermes_app/src/files/files_failure.dart';
import 'package:hermes_app/src/files/files_models.dart';
import 'package:hermes_app/src/files/hermes_files_repository.dart';
import 'package:hermes_app/src/files/server_path.dart';
import 'package:hermes_app/src/kanban/hermes_plugins_repository.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/mcp/hermes_mcp_repository.dart';
import 'package:hermes_app/src/plugins/hermes_plugin_manager_repository.dart';
import 'package:hermes_app/src/plugins/installed_plugin.dart';
import 'package:hermes_app/src/plugins/plugin_updates.dart';
import 'package:hermes_app/src/plugins/provider_settings.dart';
import 'package:hermes_app/src/models/hermes_models_repository.dart';
import 'package:hermes_app/src/models/model_provider_option.dart';
import 'package:hermes_app/src/platform_hint/platform_hint_repository.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/profiles/profile_resolver.dart';
import 'package:hermes_app/src/profiles/soul/soul_repository.dart';
import 'package:hermes_app/src/providers/provider_models.dart';
import 'package:hermes_app/src/providers/provider_results.dart';
import 'package:hermes_app/src/providers/providers_repository.dart';
import 'package:hermes_app/src/schedules/hermes_cron_repository.dart';
import 'package:hermes_app/src/schedules/job_draft.dart';
import 'package:hermes_app/src/schedules/schedule_models.dart';
import 'package:hermes_app/src/schedules/schedule_spec.dart';
import 'package:hermes_app/src/server_care/action_status.dart';
import 'package:hermes_app/src/server_care/care_result.dart';
import 'package:hermes_app/src/server_care/doctor_report.dart';
import 'package:hermes_app/src/server_care/log_line.dart';
import 'package:hermes_app/src/server_care/server_status.dart';
import 'package:hermes_app/src/server_care/server_care_repository.dart';
import 'package:hermes_app/src/skills/curator/curator_result.dart';
import 'package:hermes_app/src/skills/curator/curator_status.dart';
import 'package:hermes_app/src/skills/curator/hermes_curator_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_hub_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/telemetry/hermes_server_attributes.dart';
import 'package:hermes_app/src/tools/hermes_tools_repository.dart';
import 'package:hermes_app/src/tools/tools_models.dart';
import 'package:hermes_app/src/tools/toolset_risk.dart';
import 'package:hermes_app/src/voice/calls/call_config.dart';
import 'package:hermes_app/src/voice/calls/voice_model_route.dart';
import 'package:hermes_app/src/voice/synthesized_speech.dart';
import 'package:hermes_app/src/voice/voice_support.dart';
import 'package:hermes_app/src/voice/wav.dart';
import 'package:hermes_app/src/workspaces/hermes_workspaces_repository.dart';
import 'package:hermes_app/src/workspaces/workspace_models.dart';

import 'support/attachment_fixtures.dart';

/// Runs the repositories against a real Hermes dashboard, to check the
/// response shapes they parse (the spec declares none for these routes), and
/// the chat gateway over its websocket.
///
///     scripts/dev-backend.sh start
///     HERMES_DEV_URL=$(scripts/dev-backend.sh url) flutter test \
///       test/real_backend_contract_test.dart
///
/// Skipped when `HERMES_DEV_URL` is unset. Use a throwaway backend: the
/// profile test switches the active profile back to `default`, the setup
/// test writes and then clears a Telegram token (skipped if one is set), the
/// skills test switches one skill off and back on, the plugin tests switch a
/// bundled plugin off and on and hide and show it, then put both back, and
/// the session tests rename, pin and archive the newest session, then undo it
/// (a title the session had not set is left as its displayed one). Deleting
/// is not tried. The attachment tests create gateway sessions and attach
/// images and files to them, but never submit a prompt. The gateway tests
/// that stream a reply make real model calls, which cost money and need a
/// provider configured in the backend, so they also need
/// `HERMES_DEV_MODEL_CALLS=1`. The Telegram pairing test contacts the hosted
/// setup service, so it also needs `HERMES_DEV_TELEGRAM_PAIRING=1`. The MCP
/// tests add servers named `contract-check-…` to the default profile and
/// remove them again; the probes connect to a minimal MCP server this test
/// starts on the loopback interface. The custom-server tests add and replace
/// servers named `contract-check-…` the same way, and the replace test saves
/// the whole `mcp_servers` map back unchanged. The catalog test installs `context7`
/// (no credentials, no build) and removes it, and the sign-in test starts and
/// cancels a flow against a minimal OAuth provider on the loopback interface.
/// The model provider tests only read the five list routes and call both
/// validate routes with an empty value; the read-only group saves no key,
/// starts no sign-in and removes nothing.
/// The model provider write tests create three throwaway profiles named
/// `contract-check-key-…`, `-endpoint-…` and `-pool-…`, save fake keys, a
/// custom endpoint that points at a model served on the loopback interface, a
/// manual pool entry and a `moa` preset into them, remove a key, and delete
/// the profiles after; the local-runtime row test stages an empty `.gguf` in
/// `$HERMES_DEV_HOME/models` (skipped without `HERMES_DEV_HOME`) and removes it.
/// Nothing reaches a real provider. The tool write tests do the same with a
/// profile named `contract-check-tools-…`: they switch toolsets, pick a
/// provider with a fake key, a model and a terminal backend, and chat with a
/// scripted model; no install step is started. These write groups create and
/// delete profiles, so a second run against the same backend fails until it
/// restarts. Fake keys go only to the backend, and no test saves a key for a
/// hosted provider (Hermes would fetch that provider's catalog with it): the
/// provider tests use LM Studio pointed at the loopback server, the tool test
/// FAL.ai, whose catalog is built in.
/// The media tests write throwaway files under the backend's `images` folder
/// and the system temp directory, so they need a backend on this machine, and
/// delete them after. The scripted-model tests create a throwaway profile
/// named `contract-check-…` (Hermes also writes its `~/.local/bin` wrapper)
/// whose model is a scripted one this test serves on the loopback interface,
/// so their turns cost nothing; the agent runs `rm -rf` on a folder the test
/// made in the system temp directory, and the profile is deleted after. Hermes
/// keeps the deleted profile's state open, so a second run against the same
/// backend fails ("Named profile home does not exist") until it restarts.
/// The server files tests only read: they list, read and download files in
/// the folder the dashboard runs in, and in a folder they make in the system
/// temp directory (or under `HERMES_DEV_FILES_ROOT`), and write nothing on
/// the backend. `HERMES_DEV_HOME` (the backend's state folder) enables the
/// live-database check, which opens a gateway session and closes it. The
/// working directory tests create a project over the gateway and delete it.
/// The session export tests create chats on a scripted model in a throwaway
/// profile named `contract-export-…` (deleted after; like the other
/// throwaway-profile tests they fail on a second run until the backend
/// restarts), undo a turn and compress one, and only read the export.
/// The checkpoint and context tests run a scripted model on the default
/// profile (and put its config back); they write throwaway folders under the
/// system temp directory, and with `HERMES_DEV_CHECKPOINTS=1` (the backend
/// started with `HERMES_TUI_CHECKPOINTS=1`) they restore files there. They
/// need a fresh backend, and `HERMES_DEV_HOME` for the memory and
/// first-checkpoint checks. `HERMES_DEV_RECORD=<dir>` writes their raw answers
/// to `recorded-on.json` or `recorded-off.json` there, for refreshing
/// `test/fixtures/gateway/` after scrubbing.
/// The skill curator tests pause and run it on a throwaway profile named
/// `contract-check-curator-…` (one pass without a model, deleted after; a
/// second run needs a fresh backend).
void main() {
  final url = Platform.environment['HERMES_DEV_URL'];
  final skip = url == null ? 'set HERMES_DEV_URL to run' : null;
  final modelSkip =
      skip ??
      (Platform.environment['HERMES_DEV_MODEL_CALLS'] == '1'
          ? null
          : 'set HERMES_DEV_MODEL_CALLS=1 to make real model calls');

  late HermesApiClient client;
  String? sessionToken;

  setUpAll(() async {
    if (url == null) return;
    final page = await Dio().get<String>('$url/');
    final token = RegExp(r'__HERMES_SESSION_TOKEN__="([^"]+)"')
        .firstMatch(page.data ?? '')
        ?.group(1);
    sessionToken = token;
    client = HermesApiClient(
      Dio(
        BaseOptions(baseUrl: url, headers: {'X-Hermes-Session-Token': ?token}),
      ),
    );
  });

  test('the status carries the fields telemetry describes the server '
      'with', () async {
    final status = (await Dio().get<Map<String, dynamic>>('$url/api/status'))
        .data!;

    expect(status['version'], isA<String>());
    expect(status['config_version'], isA<int>());
    expect(status['auth_required'], isA<bool>());
    expect(status['auth_providers'], everyElement(isA<String>()));
    expect(status['gateway_mode'], isA<String>());
    expect(status['profiles'], everyElement(isA<String>()));
    expect(status['gateway_state'], anyOf(isNull, isA<String>()));
    expect(status['overall'], anyOf('ok', 'degraded'));
    if (status.containsKey('install_id')) {
      expect(status['install_id'], isA<String>());
    }
    expect(
      hermesServerAttributes(status).keys,
      containsAll([
        'hermes.version',
        'hermes.config_version',
        'hermes.auth.required',
        'hermes.gateway.mode',
        'hermes.overall',
      ]),
    );
  }, skip: skip);

  group('server care', () {
    // Read-only: no update, restart or start is ever called here. The doctor
    // check does not modify anything (the route never passes --fix).
    late ServerCareRepository care;
    setUp(() => care = ServerCareRepository(client));

    T value<T>(CareResult<T> r) {
      expect(r, isA<CareOk<T>>(), reason: 'the route answered: $r');
      return (r as CareOk<T>).value;
    }

    test('status carries the fields the headline reads', () async {
      final status = value(await care.status(profile: 'default'));
      // A checkout without version metadata answers "unknown", which reads
      // as no version.
      expect(status.version, anyOf(isNull, isNot(isEmpty)));
      expect(status.version?.toLowerCase(), isNot('unknown'));
      expect(status.profiles, contains('default'));
      expect(status.configVersion, isA<int>());
      expect(status.latestConfigVersion, isA<int>());
      expect(status.activeAgents, greaterThanOrEqualTo(0));
      // Null until a gateway has run on this backend.
      expect(status.gatewayStateRaw, anyOf(isNull, isA<String>()));
      expect(status.disk.pressure, isNot(Pressure.unknown));
      expect(status.storageOk, isTrue);
    });

    test(
      'health answers ok with the commit the dashboard booted from',
      () async {
        final health = value(await care.health());
        expect(health.version, anyOf(isNull, isNot(isEmpty)));
        expect(health.version?.toLowerCase(), isNot('unknown'));
        expect(
          health.commit,
          anyOf(isNull, matches(RegExp(r'^[0-9a-f]{40}$'))),
        );
      },
    );

    test('the update check answers, not forced', () async {
      final check = value(await care.checkUpdate());
      expect(check.installMethodRaw, isNotNull);
      expect(check.behind, anyOf(isNull, isA<int>()));
      if (check.behind == null) expect(check.updateAvailable, isFalse);
      expect(check.canApply, isA<bool>());
      // Guidance comes with an answer that could not check.
      if (check.behind == null) expect(check.message, isNotEmpty);
    });

    test('each log file answers lines the parser can read', () async {
      for (final file in CareLogFile.values) {
        final lines = value(await care.logs(profile: 'default', file: file));
        expect(lines, isA<List<LogLine>>(), reason: file.name);
        // No entry stands without a time except possibly the first (a tail
        // cut inside a traceback).
        expect(
          lines.skip(1).where((l) => l.isHeaderless),
          isEmpty,
          reason: '${file.name}: every entry after the first has a header',
        );
      }
      // Booting the dashboard writes to the agent log, so the real line
      // format is exercised and not an empty list.
      final agent = value(
        await care.logs(profile: 'default', file: CareLogFile.agent),
      );
      expect(agent, isNotEmpty);
      expect(agent.first.time, isNotNull);
      expect(agent.first.level, isNotNull);
      expect(agent.first.source, isNotNull);
      expect(agent.first.message, isNot(endsWith('\n')));
    });

    test('usage for 7 days has one row per day, oldest first', () async {
      final report = value(
        await care.usage(profile: 'default', days: 7, today: DateTime.now()),
      );
      expect(report.days, hasLength(7));
      // A profile whose store Hermes has not initialized yet answers 503 here
      // (the app reads that as an empty window); there is then no order to
      // check.
      List<Object?> sent = const [];
      try {
        final raw =
            (await client.raw.getUsageAnalyticsApiAnalyticsUsageGet(
                  days: 7,
                  profile: 'default',
                )).data!
                as Map;
        sent = [for (final r in raw['daily'] as List) (r as Map)['day']];
      } on DioException catch (error) {
        if (!isUninitializedStore(error)) rethrow;
      }
      if (sent.isEmpty) {
        // The fresh profile's store has no rows to order; the window above
        // already read as empty.
        return;
      }
      expect(sent, [...sent]..sort(), reason: 'the server sends oldest first');
    });

    test('a doctor run is followed to its end', () async {
      value(await care.startDoctor(profile: 'default'));
      ActionStatus? done;
      final deadline = DateTime.now().add(const Duration(minutes: 3));
      while (DateTime.now().isBefore(deadline)) {
        final status = value(await care.actionStatus(CareAction.doctor));
        if (!status.running && status.exitCode != null) {
          done = status;
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      expect(done, isNotNull, reason: 'the doctor run finished');
      // Exit 1 is a finished check that found something to fix.
      expect(done!.exitCode, anyOf(0, 1));
      expect(done.lines, isNotEmpty);
      final report = DoctorReport.parse(done.lines);
      expect(report.sections, isNotEmpty);
      expect(report.passed + report.warnings + report.problems, greaterThan(0));
      if (report.problems > 0) {
        expect(report.fixes, isNotEmpty, reason: 'problems list what to fix');
      }
    });
  }, skip: skip);

  group('skill curator (throwaway profiles)', () {
    // Pauses and runs the curator on profiles this group creates and deletes.
    // A pass has no flags here: consolidation is off, so no model is called,
    // and a profile with no skills has nothing to archive. Like the other
    // throwaway-profile groups it needs a fresh backend for a second run.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final profile = 'contract-check-curator-$stamp';
    final gone = 'contract-check-curator-gone-$stamp';
    late HermesCuratorRepository curator;

    setUpAll(() async {
      if (url == null) return;
      for (final name in [profile, gone]) {
        await client.raw.createProfileEndpointApiProfilesPost(
          profileCreate: ProfileCreate(name: name, noSkills: true),
        );
      }
      curator = HermesCuratorRepository(client);
    });

    tearDownAll(() async {
      if (url == null) return;
      DioException? firstError;
      for (final name in [profile, gone]) {
        try {
          await client.raw.deleteProfileEndpointApiProfilesNameDelete(
            name: name,
          );
        } on DioException catch (error) {
          // `gone` is already deleted when its test ran.
          if (error.response?.statusCode != 404) firstError ??= error;
        }
      }
      if (firstError != null) throw firstError;
    });

    T value<T>(CuratorResult<T> result) {
      expect(result, isA<CuratorOk<T>>(), reason: '$result');
      return (result as CuratorOk<T>).value;
    }

    test(
      'the status has the seven fields and reads without an unknown',
      () async {
        final raw =
            (await client.raw.getCuratorStatusApiCuratorGet(profile: profile))
                    .data!
                as Map;
        expect(
          raw.keys,
          containsAll([
            'enabled',
            'paused',
            'interval_hours',
            'last_run_at',
            'min_idle_hours',
            'stale_after_days',
            'archive_after_days',
          ]),
        );

        final status = value(await curator.status(profile: profile));

        expect(status.enabled, isTrue);
        expect(status.paused, isFalse);
        expect(status.intervalHours, greaterThan(0));
        expect(status.lastRun, CuratorLastRun.never);
        expect(status.minIdleHours, isNotNull);
        expect(status.staleAfterDays, isNotNull);
        expect(status.archiveAfterDays, isNotNull);
      },
    );

    test('the config has the two switches the confirmation reads', () async {
      final config =
          (await client.raw.getConfigApiConfigGet(profile: profile)).data!
              as Map;
      final section = config['curator'] as Map;

      expect(section['consolidate'], isA<bool>());
      expect(section['prune_builtins'], isA<bool>());
    });

    test('pause and resume round trip, per profile', () async {
      expect(value(await curator.setPaused(true, profile: profile)), isTrue);
      expect(value(await curator.status(profile: profile)).paused, isTrue);
      expect(
        value(await curator.status(profile: 'default')).paused,
        isFalse,
        reason: 'another profile is untouched',
      );

      expect(value(await curator.setPaused(false, profile: profile)), isFalse);
      expect(value(await curator.status(profile: profile)).paused, isFalse);
    });

    test('a profile that is gone is told from a missing route', () async {
      // Deleted here, not in the tear-down: it is the profile Hermes no
      // longer knows.
      await client.raw.deleteProfileEndpointApiProfilesNameDelete(name: gone);

      expect(await curator.status(profile: gone), isA<CuratorProfileGone>());
      expect(
        await curator.setPaused(true, profile: gone),
        isA<CuratorProfileGone>(),
      );
      expect(await curator.run(profile: gone), isA<CuratorProfileGone>());
      // Nothing was started by the last call.
      expect(value(await curator.runStatus()).running, isFalse);
    });

    test(
      'an invalid name is refused, and an unnamed run is not sent',
      () async {
        expect(
          (await curator.status(profile: 'bad name') as CuratorFailed).kind,
          CuratorFailure.refused,
        );
        expect(
          (await curator.run(profile: 'bad name') as CuratorFailed).kind,
          CuratorFailure.refused,
        );
        expect(
          (await curator.run(profile: '') as CuratorFailed).kind,
          CuratorFailure.refused,
        );
        // The unnamed run Hermes refuses with a 400 is not provoked here: it
        // does so only while several profiles are served, and alone it would
        // start a pass on the backend's own profile (the recorded answer is
        // covered by a fixture).
      },
    );

    test('a pass runs on the profile, paused or not, and is followed to its '
        'end by the header and the exit code', () async {
      value(await curator.setPaused(true, profile: profile));
      value(await curator.run(profile: profile));

      ActionStatus? done;
      final deadline = DateTime.now().add(const Duration(minutes: 2));
      while (DateTime.now().isBefore(deadline)) {
        final status = value(await curator.runStatus());
        if (!status.running && status.exitCode != null) {
          done = status;
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      value(await curator.setPaused(false, profile: profile));

      expect(done, isNotNull, reason: 'the pass finished');
      expect(done!.exitCode, 0, reason: done.lines.join('\n'));
      expect(done.startHeader, startsWith('=== curator-run started '));
      expect(done.lines, isNotEmpty);
      expect(
        value(await curator.status(profile: profile)).lastRun,
        CuratorLastRun.at,
      );
    }, timeout: const Timeout(Duration(minutes: 3)));
  }, skip: skip);

  group('voice', () {
    test('voice-config describes both directions', () async {
      final response = await client.raw
          .getClientVoiceConfigApiAudioVoiceConfigGet();
      final body = response.data! as Map;

      for (final key in ['stt', 'tts']) {
        final section = body[key] as Map;
        expect(section['mode'], anyOf('relay', 'direct'), reason: key);
        if (section['mode'] == 'relay') {
          expect(section['reason'], isA<String>(), reason: key);
        }
      }
      final stt = body['stt'] as Map;
      if (stt.containsKey('streaming')) {
        expect(stt['streaming'], isA<bool>());
      }
    }, skip: skip);

    test(
      'speak answers a data URL of audio, or fails without a provider',
      () async {
        final config = await client.raw
            .getClientVoiceConfigApiAudioVoiceConfigGet();
        final usable = VoiceSupport.fromJson(config.data).textToSpeech;
        // The default provider (Edge TTS) calls out to the internet. Without
        // a route it takes about 15 s to fail, and under CPU load a stalled
        // call outlasts the test's own 30 s limit, so the wait is bounded here
        // and an unanswered provider is skipped like a failed one.
        final cancel = CancelToken();
        try {
          final response = await client.raw
              .speakTextApiAudioSpeakPost(
                tTSSpeakRequest: TTSSpeakRequest(text: 'Hello.'),
                cancelToken: cancel,
              )
              .timeout(const Duration(seconds: 20));
          final body = response.data! as Map;
          if (body['ok'] == true) {
            // The shape Read aloud and voice calls decode.
            final speech = SynthesizedSpeech.fromJson(body);
            expect(speech.mimeType, startsWith('audio/'));
            expect(speech.bytes, isNotEmpty);
          } else {
            expect(usable, isFalse, reason: 'voice-config said it can speak');
          }
        } on DioException catch (error) {
          expect(error.response?.statusCode, greaterThanOrEqualTo(400));
          if (usable) markTestSkipped('the TTS provider failed: $error');
        } on TimeoutException {
          cancel.cancel('no answer');
          expect(usable, isTrue, reason: 'voice-config said it cannot speak');
          markTestSkipped('the TTS provider did not answer within 20 s');
        }
      },
      skip: skip,
    );

    test('the voice_chat slot carries what the call checks read', () async {
      final profile = (await HermesProfilesRepository(
        client.raw,
      ).loadActive()).active;
      final raw =
          (await client.raw.getAuxiliaryModelsApiModelAuxiliaryGet(
                profile: profile,
              )).data!
              as Map;
      final row = (raw['tasks'] as List)
          .cast<Map>()
          .where((r) => r['task'] == 'voice_chat')
          .toList();
      expect(row, hasLength(1), reason: 'the pinned Hermes has the slot');
      expect(row.single['provider'], isA<String>());
      expect(row.single['model'], isA<String>());
      expect(row.single['base_url'], anyOf(isNull, isA<String>()));
      if (row.single['effective'] != null) {
        expect(row.single['effective'], isA<Map>());
      }
      expect(raw['main'], containsPair('model', isA<String>()));
      // The app reads it into one of the four answers, never "unknown".
      expect(
        await HermesModelsRepository(client.raw)
            .loadVoiceRoute(profile: profile),
        isNot(VoiceModelRoute.unknown),
      );
    }, skip: skip);

    test('voice-live/status names the mode', () async {
      final response = await client.raw
          .getVoiceLiveStatusApiAudioVoiceLiveStatusGet();
      final body = response.data! as Map;
      expect(body['mode'], anyOf('chained', 'gpt-live'));
      expect(
        await HermesChatRepository(client.raw).voiceLiveIsGptLive(),
        body['mode'] == 'gpt-live',
      );
    }, skip: skip);

    test('a config read without defaults leaves an unset voice.stop_phrases '
        'out, so the app uses its own list', () async {
      final profile = (await HermesProfilesRepository(
        client.raw,
      ).loadActive()).active;
      final body =
          (await client.raw.getConfigApiConfigGet(
                profile: profile,
                includeDefaults: false,
              )).data!
              as Map;
      final voice = body['voice'];
      if (voice is Map) {
        expect(voice.containsKey('stop_phrases'), isFalse);
      }
      final config = VoiceCallConfig.fromJson(body);
      expect(config.stopPhrases, VoiceCallConfig.defaultStopPhrases);
      expect(config.silence, VoiceCallConfig.defaultSilence);
    }, skip: skip);

    test(
      'speak-stream starts with a rate and PCM, or says fallback, or errors',
      () async {
        final connect = hermesMixedSocketConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
          path: '/api/audio/speak-stream',
        );
        final channel = await connect();
        channel.sink
          ..add(jsonEncode({'text': 'Hello.'}))
          ..add(jsonEncode({'done': true}));
        final text = <Map>[];
        var pcm = 0;
        await channel.stream
            .map((frame) {
              if (frame is String) text.add(jsonDecode(frame) as Map);
              if (frame is List<int>) pcm += frame.length;
              return text.isEmpty ? null : text.last['type'];
            })
            .firstWhere(
              (type) => const {'end', 'fallback', 'error'}.contains(type),
            )
            .timeout(const Duration(seconds: 60));
        await channel.sink.close();
        final types = text.map((f) => f['type']).toList();
        if (types.contains('start')) {
          final start = text.firstWhere((f) => f['type'] == 'start');
          expect(start['sample_rate'], isA<int>());
          expect(start['channels'], 1);
          expect(types.last, 'end');
          expect(pcm, greaterThan(0));
          expect(pcm.isEven, isTrue, reason: 's16le samples');
        } else {
          expect(types.single, anyOf('fallback', 'error'));
        }
      },
      skip: modelSkip,
    );

    test('a speech-to-text lease is taken and released', () async {
      final repository = HermesChatRepository(client.raw);

      try {
        await repository.holdSpeechToText(
          'app:voice-input:contract',
          active: true,
        );
      } on DioException catch (error) {
        // The route came in Hermes v0.21.6; the app ignores its absence.
        if (const {404, 405}.contains(error.response?.statusCode)) {
          markTestSkipped('stt-lease is not on this Hermes');
          return;
        }
        rethrow;
      }
      await repository.holdSpeechToText(
        'app:voice-input:contract',
        active: false,
      );
    }, skip: skip);

    test('a second of silence transcribes to nothing, or fails without a '
        'speech-to-text provider', () async {
      final silence = wavFromPcm16(Uint8List(32000), sampleRate: 16000);
      try {
        final text = await HermesChatRepository(client.raw)
            .transcribe(silence, mimeType: 'audio/wav');
        expect(text, isEmpty);
      } on DioException catch (error) {
        expect(error.response?.statusCode, anyOf(400, 500));
      }
    }, skip: skip);

    test(
      'transcribe-stream answers eos with a final or an error frame',
      () async {
        final config =
            (await client.raw.getClientVoiceConfigApiAudioVoiceConfigGet())
                    .data!
                as Map;
        // The socket came in Hermes v0.21.6, together with `stt.streaming`.
        if (!(config['stt'] as Map).containsKey('streaming')) {
          markTestSkipped('transcribe-stream is not on this Hermes');
          return;
        }
        final connect = hermesMixedSocketConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
          path: '/api/audio/transcribe-stream',
        );
        final channel = await connect();
        channel.sink
          ..add(jsonEncode({'sample_rate': 16000}))
          ..add(Uint8List(3200))
          ..add(jsonEncode({'eos': true}));

        final frame = await channel.stream
            .where((f) => f is String)
            .map((f) => jsonDecode(f! as String) as Map)
            .firstWhere((f) => f['type'] != 'partial')
            .timeout(const Duration(seconds: 60));
        await channel.sink.close();

        expect(frame['type'], anyOf('final', 'error'));
        if (frame['type'] == 'final') {
          expect(frame['transcript'], isA<String>());
        } else {
          expect(frame['message'], isA<String>());
        }
      },
      skip: skip,
    );
  });

  test('sessions load as threads', () async {
    final threads = await HermesChatRepository(client.raw).loadThreads();

    expect(threads.every((t) => t.id.isNotEmpty && t.title.isNotEmpty), isTrue);
  }, skip: skip);

  test('the first session\'s messages load', () async {
    final repository = HermesChatRepository(client.raw);
    final threads = await repository.loadThreads();
    if (threads.isEmpty) return;

    final messages = await repository.loadMessages(threads.first.id);

    expect(messages.every((m) => m.id.startsWith(threads.first.id)), isTrue);
  }, skip: skip);

  test('a session pages back from its newest rows', () async {
    final repository = HermesChatRepository(client.raw);
    final threads = await repository.loadThreads();
    if (threads.isEmpty) return;

    final newest = await repository.loadMessagePage(threads.first.id, limit: 2);
    final older = await repository.loadMessagePage(
      threads.first.id,
      limit: 2,
      offset: newest.rows,
    );

    expect(newest.rows, lessThanOrEqualTo(2));
    expect(older.rows, lessThanOrEqualTo(2));
    expect(
      older.messages.every((m) => m.id.startsWith(threads.first.id)),
      isTrue,
    );
  }, skip: skip);

  test('a session is found by its id through the search', () async {
    final repository = HermesChatRepository(client.raw);
    final threads = await repository.loadThreads();
    if (threads.isEmpty) return;
    final id = threads.first.id;

    final response = await client.raw.searchSessionsApiSessionsSearchGet(q: id);
    final hits = await repository.searchThreads(id);

    expect(
      response.data,
      isA<Map>().having((b) => b['results'], 'results', isA<List>()),
    );
    final rows = (response.data! as Map)['results'] as List;
    expect(rows, everyElement(containsPair('session_id', isA<String>())));
    expect(hits, isNotEmpty);
    expect(hits.length, rows.length);
    expect(hits.every((h) => h.id.isNotEmpty && h.title.isNotEmpty), isTrue);
  }, skip: skip);

  test(
    'the active profile reports both the CLI default and the scope',
    () async {
      final active = await HermesProfilesRepository(client.raw).loadActive();

      expect(active.active, isNotEmpty);
      expect(active.current, isNotEmpty);
    },
    skip: skip,
  );

  test('sessions and their messages load per profile', () async {
    final active = (await HermesProfilesRepository(
      client.raw,
    ).loadActive()).active;
    final repository = HermesChatRepository(client.raw);

    final threads = await repository.loadThreads(profile: active);
    if (threads.isEmpty) return;
    final messages = await repository.loadMessages(
      threads.first.id,
      profile: active,
    );

    expect(messages.every((m) => m.id.startsWith(threads.first.id)), isTrue);
  }, skip: skip);

  test('an unknown profile is refused rather than read as empty', () async {
    final repository = HermesChatRepository(client.raw);

    expect(
      repository.loadThreads(profile: 'no-such-profile'),
      throwsA(isA<DioException>()),
    );
  }, skip: skip);

  test('session pages follow each other without gaps', () async {
    final repository = HermesChatRepository(client.raw);
    final first = await repository.loadThreadPage(limit: 2);
    if (!first.hasMore) return;

    final second = await repository.loadThreadPage(
      limit: 2,
      offset: first.nextOffset,
    );

    final pinnedIds = {
      for (final t in [...first.threads, ...second.threads])
        if (t.pinned) t.id,
    };
    final ids = {for (final t in first.threads) t.id};
    expect(
      second.threads.where(
        (t) => ids.contains(t.id) && !pinnedIds.contains(t.id),
      ),
      isEmpty,
    );
  }, skip: skip);

  test('a session can be renamed and renamed back', () async {
    final repository = HermesChatRepository(client.raw);
    final threads = await repository.loadThreads();
    if (threads.isEmpty) return;
    final thread = threads.first;
    final renamed = 'contract check ${DateTime.now().microsecondsSinceEpoch}';

    try {
      expect(
        (await repository.renameThread(thread.id, renamed)).title,
        renamed,
      );
      final reloaded = await repository.loadThreads();
      expect(reloaded.firstWhere((t) => t.id == thread.id).title, renamed);
    } finally {
      await repository.renameThread(thread.id, thread.title);
    }
  }, skip: skip);

  test('a session can be pinned and unpinned', () async {
    final repository = HermesChatRepository(client.raw);
    final threads = await repository.loadThreads();
    if (threads.isEmpty) return;
    final thread = threads.firstWhere(
      (t) => !t.pinned,
      orElse: () => threads.first,
    );

    try {
      await repository.setPinned(thread.id, !thread.pinned);
      final flipped = (await repository.loadThreads()).firstWhere(
        (t) => t.id == thread.id,
      );
      expect(flipped.pinned, !thread.pinned);
    } finally {
      await repository.setPinned(thread.id, thread.pinned);
    }
  }, skip: skip);

  test('an archived session leaves the list and comes back', () async {
    final repository = HermesChatRepository(client.raw);
    final threads = await repository.loadThreads();
    if (threads.isEmpty) return;
    final thread = threads.first;

    try {
      await repository.archiveThread(thread.id);
      final after = await repository.loadThreads();
      expect(after.map((t) => t.id), isNot(contains(thread.id)));
    } finally {
      await client.raw.renameSessionEndpointApiSessionsSessionIdPatch(
        sessionId: thread.id,
        sessionRename: SessionRename(archived: false),
      );
    }
    final restored = await repository.loadThreads();
    expect(restored.map((t) => t.id), contains(thread.id));
  }, skip: skip);

  test('profiles load and the active one can be set', () async {
    final repository = HermesProfilesRepository(client.raw);

    final overview = await repository.load();
    await repository.setActive(overview.active);

    expect(overview.profiles.map((p) => p.name), contains(overview.active));
  }, skip: skip);

  test('model options carry the fields the model picker reads', () async {
    final profile = (await HermesProfilesRepository(
      client.raw,
    ).loadActive()).active;

    final raw =
        (await client.raw.getModelOptionsApiModelOptionsGet(profile: profile))
                .data!
            as Map<String, dynamic>;
    expect(raw['providers'], isA<List<dynamic>>());
    expect(raw['model'], isA<String>());
    expect(raw['provider'], isA<String>());
    for (final row in (raw['providers'] as List).cast<Map<String, dynamic>>()) {
      expect(row['slug'], isA<String>());
      expect(row['models'], isA<List<dynamic>>());
      if (row['capabilities'] case final Map<String, dynamic> caps) {
        for (final cap in caps.values.cast<Map<String, dynamic>>()) {
          expect(cap['reasoning'], anyOf(isNull, isA<bool>()));
        }
      }
    }

    final options = await HermesModelsRepository(client.raw)
        .load(profile: profile);
    expect(options.providers.every((p) => p.models.isNotEmpty), isTrue);
  }, skip: skip);

  test('helper model slots carry the fields the settings read', () async {
    final profile = (await HermesProfilesRepository(
      client.raw,
    ).loadActive()).active;

    final raw =
        (await client.raw.getAuxiliaryModelsApiModelAuxiliaryGet(
              profile: profile,
            )).data!
            as Map<String, dynamic>;
    final tasks = (raw['tasks'] as List).cast<Map<String, dynamic>>();
    expect(tasks, isNotEmpty);
    for (final row in tasks) {
      expect(row['task'], isA<String>());
      expect(row['provider'], isA<String>());
      expect(row['model'], isA<String>());
      expect(row['reasoning_effort'], anyOf(isNull, isA<String>()));
    }
    expect(raw['main'], containsPair('model', isA<String>()));
    expect(raw['main'], containsPair('provider', isA<String>()));

    final models = await HermesModelsRepository(client.raw)
        .loadAuxiliary(profile: profile);
    expect(models.slots.map((s) => s.task), tasks.map((r) => r['task']));
  }, skip: skip);

  test('a profile takes its own default model back', () async {
    final profile = (await HermesProfilesRepository(
      client.raw,
    ).loadActive()).active;
    final current = (await HermesModelsRepository(
      client.raw,
    ).load(profile: profile)).current;
    if (current == null) {
      markTestSkipped('the dev backend has no default model');
      return;
    }

    final warning = await HermesModelsRepository(client.raw)
        .assignMain(current, profile: profile);

    expect(warning, isNull);
    final after = (await HermesModelsRepository(
      client.raw,
    ).load(profile: profile)).current;
    expect(after, current);
  }, skip: skip);

  test('the app hint is saved per profile without touching the rest', () async {
    final hints = PlatformHintRepository(client.raw);
    final profiles = await HermesProfilesRepository(client.raw).list();
    expect(profiles, isNotEmpty);
    final profile = profiles.last.name;
    Future<Map<dynamic, dynamic>> saved() async =>
        (await client.raw.getConfigApiConfigGet(
              profile: profile,
              includeDefaults: false,
            )).data!
            as Map;
    final before = await saved();

    expect(await hints.state(profile), isNotNull);
    await hints.write(profile);

    expect(await hints.state(profile), PlatformHintState.current);
    final after = await saved();
    for (final key in before.keys.where((k) => k != 'platform_hints')) {
      expect(after[key], before[key], reason: '$key');
    }
  }, skip: skip);

  test('the MoA config carries the fields the settings read', () async {
    final profile = (await HermesProfilesRepository(
      client.raw,
    ).loadActive()).active;

    final raw =
        (await client.raw.getMoaModelsApiModelMoaGet(profile: profile)).data!
            as Map<String, dynamic>;
    final name = raw['default_preset'] as String;
    final preset = (raw['presets'] as Map<String, dynamic>)[name] as Map;
    for (final slot in [
      ...(preset['reference_models'] as List).cast<Map<String, dynamic>>(),
      preset['aggregator'] as Map<String, dynamic>,
    ]) {
      expect(slot['provider'], isA<String>());
      expect(slot['model'], isA<String>());
      expect(slot['reasoning_effort'], anyOf(isNull, isA<String>()));
    }

    final moa = await HermesModelsRepository(client.raw)
        .loadMoa(profile: profile);
    expect(moa?.slots.last.label, 'Aggregator');
    // The generated payload must accept what the server hands out, or a save
    // could not be built.
    expect(() => MoaConfigPayload.fromJson(moa!.toJson()), returnsNormally);
  }, skip: skip);

  test('skills load with their source, read, and switch off and on', () async {
    final repository = HermesSkillsRepository(client.raw);
    final skills = await repository.list();
    expect(skills, isNotEmpty);
    expect(skills.every((s) => s.name.isNotEmpty), isTrue);

    final skill = skills.first;
    expect(await repository.content(skill.name), isNotEmpty);

    await repository.setEnabled(skill.name, !skill.enabled);
    try {
      final flipped = (await repository.list()).firstWhere(
        (s) => s.name == skill.name,
      );
      expect(flipped.enabled, !skill.enabled);
    } finally {
      await repository.setEnabled(skill.name, skill.enabled);
    }
  }, skip: skip);

  test('the hub catalog, a preview and a scan parse', () async {
    final repository = HermesSkillsHubRepository(client.raw);
    final overview = await repository.overview();
    expect(overview.official, isNotEmpty);
    expect(overview.sources, isNotEmpty);

    final skill = overview.official.first;
    final preview = await repository.preview(skill.identifier);
    expect(preview.skillMd, isNotEmpty);

    final scan = await repository.scan(skill.identifier);
    expect(scan.identifier, skill.identifier);
    expect(scan.policy, InstallPolicy.allow);
  }, skip: skip);

  test('messaging platforms load as bots', () async {
    final bots = await HermesMessagingRepository(client.raw).load();

    expect(bots, isNotEmpty);
    expect(bots.every((b) => b.name.isNotEmpty), isTrue);
  }, skip: skip);

  group('model providers (read only)', () {
    // Reads the five list routes and calls both validate routes with an empty
    // value, so nothing reaches a provider or an endpoint. No key is saved,
    // no sign-in started and nothing removed here.
    Map<String, dynamic> object(Object? body, String route) {
      expect(body, isA<Map<String, dynamic>>(), reason: route);
      return body! as Map<String, dynamic>;
    }

    test(
      'model options with the unconfigured rows carry the provider fields',
      () async {
        final body = object(
          (await client.raw.getModelOptionsApiModelOptionsGet(
            profile: 'default',
            includeUnconfigured: true,
          )).data,
          'options',
        );
        expect(body['model'], anyOf(isNull, isA<String>()));
        expect(body['provider'], anyOf(isNull, isA<String>()));
        final rows = (body['providers']! as List).cast<Map<String, dynamic>>();
        expect(rows, isNotEmpty);
        for (final row in rows) {
          expect(row['slug'], isA<String>());
          expect(row['name'], anyOf(isNull, isA<String>()));
          expect(row['authenticated'], anyOf(isNull, isA<bool>()));
          expect(row['is_current'], anyOf(isNull, isA<bool>()));
          expect(row['models'], anyOf(isNull, isA<List<dynamic>>()));
          if (row['authenticated'] == false) {
            expect(row['auth_type'], anyOf(isNull, isA<String>()));
            expect(row['key_env'], anyOf(isNull, isA<String>()));
          }
        }
      },
    );

    test('env variables carry the provider key fields', () async {
      final body = object(
        (await client.raw.getEnvVarsApiEnvGet(profile: 'default')).data,
        'env',
      );
      final providerKeys = body.values.cast<Map<String, dynamic>>().where(
        (row) => row['category'] == 'provider',
      );
      expect(providerKeys, isNotEmpty);
      for (final row in providerKeys) {
        expect(row['provider'], isA<String>());
        expect(row['is_set'], isA<bool>());
        expect(row['is_password'], isA<bool>());
        expect(row['provider_primary'], anyOf(isNull, isA<bool>()));
        expect(row['url'], anyOf(isNull, isA<String>()));
        expect(row['redacted_value'], anyOf(isNull, isA<String>()));
      }
    });

    test('OAuth providers carry their flow and status', () async {
      final body = object(
        (await client.raw.listOauthProvidersApiProvidersOauthGet(
          profile: 'default',
        )).data,
        'oauth',
      );
      final rows = (body['providers']! as List).cast<Map<String, dynamic>>();
      expect(rows, isNotEmpty);
      for (final row in rows) {
        expect(row['id'], isA<String>());
        expect(row['flow'], anyOf('device_code', 'external'));
        expect(row['disconnectable'], isA<bool>());
        expect((row['status']! as Map)['logged_in'], isA<bool>());
      }
    });

    test('custom endpoints carry the endpoint fields', () async {
      final body = object(
        (await client.raw.listCustomEndpointsApiProvidersCustomEndpointsGet(
          profile: 'default',
        )).data,
        'endpoints',
      );
      for (final row
          in (body['endpoints']! as List).cast<Map<String, dynamic>>()) {
        expect(row['id'], isA<String>());
        expect(row['base_url'], isA<String>());
        expect(row['has_api_key'], isA<bool>());
        expect(row['is_current'], anyOf(isNull, isA<bool>()));
      }
    });

    test('the credential pool carries source and auth type', () async {
      final body = object(
        (await client.raw.listCredentialPoolApiCredentialsPoolGet(
          profile: 'default',
        )).data,
        'pool',
      );
      for (final group
          in (body['providers']! as List).cast<Map<String, dynamic>>()) {
        expect(group['provider'], isA<String>());
        for (final entry
            in (group['entries']! as List).cast<Map<String, dynamic>>()) {
          expect(entry['source'], anyOf(isNull, isA<String>()));
          expect(entry['auth_type'], anyOf(isNull, isA<String>()));
        }
      }
    });

    test('the five routes load and merge without a skipped row', () async {
      final snapshot = await ProvidersRepository(client.raw).load('default');
      expect(snapshot, isA<ProvidersLoaded>());
      final loaded = snapshot as ProvidersLoaded;
      for (final source in ProviderSource.values) {
        expect(loaded.state(source), isA<SourceOk>(), reason: source.name);
      }
      expect(loaded.catalog.skippedRows, 0);
      expect(loaded.catalog.entries, isNotEmpty);
    });

    test('the provider key check answers its three fields, or refuses an '
        'empty value', () async {
      final response = await client.raw
          .validateProviderCredentialApiProvidersValidatePost(
            envVarUpdate: EnvVarUpdate(key: 'OPENROUTER_API_KEY', value: ''),
            validateStatus: (_) => true,
          );
      if (response.statusCode == 200) {
        final body = object(response.data, 'validate');
        expect(body['ok'], isA<bool>());
        expect(body['reachable'], isA<bool>());
        expect(body['message'], anyOf(isNull, isA<String>()));
      } else {
        expect(response.statusCode, lessThan(500));
      }
    });

    test('the endpoint check answers its fields, or refuses an empty '
        'address', () async {
      final response = await client.raw
          .validateCustomEndpointApiProvidersCustomEndpointsValidatePost(
            customEndpointUpdate: CustomEndpointUpdate(
              name: '',
              baseUrl: '',
              model: '',
            ),
            validateStatus: (_) => true,
          );
      if (response.statusCode == 200) {
        final body = object(response.data, 'endpoint validate');
        expect(body['ok'], isA<bool>());
        expect(body['reachable'], isA<bool>());
        expect(body['models'], anyOf(isNull, isA<List<dynamic>>()));
        expect(body['resolved_base_url'], anyOf(isNull, isA<String>()));
      } else {
        expect(response.statusCode, lessThan(500));
      }
    });
  }, skip: skip);

  group('plugins', () {
    late HermesPluginManagerRepository repository;

    setUp(() => repository = HermesPluginManagerRepository(client.raw));

    Future<InstalledPlugin?> bundledPlugin() async =>
        (await repository.load()).where((p) => p.bundled).firstOrNull;

    test('the hub lists plugins with the fields the app reads', () async {
      final plugins = await repository.load();

      expect(plugins, isNotEmpty);
      expect(plugins.every((p) => p.name.isNotEmpty), isTrue);
      expect(plugins.any((p) => p.bundled), isTrue);
      expect(
        plugins.where((p) => p.bundled).every((p) => !p.canRemove),
        isTrue,
      );
    }, skip: skip);

    test(
      'a bundled plugin can be turned off and on, and the hub follows',
      () async {
        final plugin = await bundledPlugin();
        if (plugin == null) return;
        final wasEnabled = plugin.status == PluginStatus.enabled;
        addTearDown(() => repository.setEnabled(plugin.name, wasEnabled));

        final changed = await repository.setEnabled(plugin.name, !wasEnabled);
        final after = (await repository.load()).singleWhere(
          (p) => p.name == plugin.name,
        );

        expect(changed.ok, isTrue);
        expect(
          after.status,
          wasEnabled ? PluginStatus.disabled : PluginStatus.enabled,
        );
      },
      skip: skip,
    );

    test('hiding a plugin shows in user_hidden and can be undone', () async {
      final plugin = await bundledPlugin();
      if (plugin == null) return;
      addTearDown(() => repository.setHidden(plugin.name, plugin.hidden));

      final hidden = await repository.setHidden(plugin.name, !plugin.hidden);
      final after = (await repository.load()).singleWhere(
        (p) => p.name == plugin.name,
      );

      expect(hidden.ok, isTrue);
      expect(after.hidden, !plugin.hidden);
    }, skip: skip);

    test('an unknown plugin is refused with a reason', () async {
      final result = await repository.setEnabled('no-such-plugin-here', true);

      expect(result.ok, isFalse);
      expect(result.message, isNotEmpty);
    }, skip: skip);

    test('the auto-update switch reads, changes and restores', () async {
      final before = await repository.loadAutoUpdate();
      expect(before, isNotNull);
      addTearDown(() => repository.setAutoUpdate(before!.enabled));

      final written = await repository.setAutoUpdate(!before!.enabled);
      expect(written, isA<PluginAutoUpdateWritten>());
      expect(
        (written as PluginAutoUpdateWritten).state.enabled,
        !before.enabled,
      );
      expect((await repository.loadAutoUpdate())?.enabled, !before.enabled);
    }, skip: skip);

    test('update-all answers a summary', () async {
      final answer = await repository.updateAll();

      expect(answer, isA<PluginUpdateAllDone>());
      final summary = (answer as PluginUpdateAllDone).summary;
      expect(summary.results.every((r) => r.name.isNotEmpty), isTrue);
      expect(summary.skipped.every((s) => s.name.isNotEmpty), isTrue);
    }, skip: skip);

    test('the catalog loads with the fields the app reads', () async {
      final entries = await repository.loadCatalog();

      expect(entries, isNotEmpty);
      expect(entries.every((e) => e.name.isNotEmpty), isTrue);
      expect(entries.every((e) => e.commit.length >= 7), isTrue);
      expect(entries.any((e) => e.description.isNotEmpty), isTrue);
      expect(entries.any((e) => e.providesTools.isNotEmpty), isTrue);
      expect(entries.any((e) => e.requiresEnv.isNotEmpty), isTrue);
    }, skip: skip);

    test(
      'installing a name that is not in the catalog is refused with a reason',
      () async {
        final result = await repository.installFromCatalog(
          'no-such-catalog-entry',
        );

        expect(result.ok, isFalse);
        expect(result.timedOut, isFalse);
        expect(result.message, contains('not in the Hermes plugin catalog'));
      },
      skip: skip,
    );

    test('installing an unusable source is refused with a reason', () async {
      final result = await repository.installFromSource('not a plugin source');

      expect(result.ok, isFalse);
      expect(result.message, isNotEmpty);
    }, skip: skip);

    test(
      'the provider settings load with a status for each provider',
      () async {
        final settings = await repository.loadProviders();

        expect(settings.memoryOptions, isNotEmpty);
        expect(settings.memoryOptions.every((o) => o.name.isNotEmpty), isTrue);
        final hub =
            (await client.raw.getPluginsHubApiDashboardPluginsHubGet()).data
                as Map<String, dynamic>;
        final providers = hub['providers'] as Map<String, dynamic>;
        final options = (providers['memory_options'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(
          {
            for (final option in settings.memoryOptions)
              option.name: option.status,
          },
          {
            for (final option in options)
              option['name'] as String: switch (option['status']) {
                'ready' => ProviderStatus.ready,
                'needs_config' => ProviderStatus.needsSetup,
                _ => ProviderStatus.unavailable,
              },
          },
        );
        expect(settings.contextEngine, isNotEmpty);
      },
      skip: skip,
    );

    test('saving the memory provider already in use is accepted', () async {
      final settings = await repository.loadProviders();

      final result = await repository.saveProviders(
        memoryProvider: settings.memoryProvider,
      );

      expect(result.ok, isTrue);
      expect(
        (await repository.loadProviders()).memoryProvider,
        settings.memoryProvider,
      );
    }, skip: skip);

    test(
      'picking a provider that is not ready is refused with a reason',
      () async {
        final settings = await repository.loadProviders();
        final notReady = settings.memoryOptions
            .where((o) => !o.ready)
            .firstOrNull;
        if (notReady == null) return;

        final result = await repository.saveProviders(
          memoryProvider: notReady.name,
        );

        expect(result.ok, isFalse);
        expect(result.message, contains('not ready'));
        expect(
          (await repository.loadProviders()).memoryProvider,
          settings.memoryProvider,
        );
      },
      skip: skip,
    );

    test(
      'a nested plugin name reaches its route as one encoded segment',
      () async {
        final result = await repository.setEnabled('no/such/plugin', true);

        expect(result.ok, isFalse);
        expect(result.message, contains('not installed'));
      },
      skip: skip,
    );
  });

  test('the gateway accepts the server-request capability and lists what it '
      'may ask', () async {
    final rpc = GatewayRpcClient(
      await hermesGatewayConnect(
        baseUrl: url!,
        authRequired: false,
        api: client,
      )(),
    );
    addTearDown(rpc.close);

    final result = await rpc.request('client.capabilities', {
      'server_requests': true,
    });

    expect(
      (result['server_requests'] as List).cast<String>(),
      containsAll(['approval', 'clarify', 'sudo', 'secret']),
    );
  }, skip: skip);

  group('the Bot Screen over the gateway (no model call)', () {
    late GatewayRpcClient rpc;
    late BotScreenRepository screen;

    setUp(() async {
      rpc = GatewayRpcClient(
        await hermesGatewayConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
        )(),
      );
      addTearDown(rpc.close);
      screen = BotScreenRepository(rpc.requestWithin);
    });

    // A macOS backend reports `supported: false` and never shows a screen;
    // set HERMES_DEV_BOT_SCREEN=1 against a Linux backend whose default
    // profile has a started screen (the verify-bot-screen skill) to check
    // the running shapes too.
    final running = Platform.environment['HERMES_DEV_BOT_SCREEN'] == '1';

    test('display.status for the default profile has the shape the app '
        'relies on', () async {
      final raw = await rpc.request('display.status', {'profile': 'default'});

      expect(raw['supported'], isA<bool>());
      expect(raw['installed'], isA<bool>());
      expect(raw['missing'], isA<List<Object?>>());
      expect(raw['running'], isA<bool>());
      expect(raw['geometry'], isA<String>());
      expect(raw['profile_key'], isA<String>());
      expect(raw['lease'], containsPair('holder', isIn(['agent', 'human'])));
      expect(raw['lease'], containsPair('epoch', isA<int>()));

      final status = switch (await screen.status(resolvedProfile('default'))) {
        BotScreenOk(:final value) => value,
        final other => fail('expected a status, got $other'),
      };
      if (running) {
        expect(status.supported, isTrue);
        expect(status.running, isTrue);
      } else if (!status.supported) {
        expect(status.running, isFalse);
      }
    }, skip: skip);

    test('display.thumbnail for the default profile is a JPEG, or says why '
        'there is none', () async {
      final raw = await rpc.request('display.thumbnail', {
        'profile': 'default',
      });
      final frame = switch (await screen.thumbnail(
        resolvedProfile('default'),
      )) {
        BotScreenOk(:final value) => value,
        final other => fail('expected a frame result, got $other'),
      };

      expect(raw, contains('data_url'));
      switch (frame) {
        case BotScreenJpeg(:final bytes):
          expect(bytes.take(2), [0xff, 0xd8]);
        case BotScreenSuppressed() || BotScreenStopped():
          expect(running, isFalse);
      }
    }, skip: skip);
  });

  group('media the agent sends (local backend, no model call)', () {
    late MediaSource media;
    late Directory temp;
    Directory? images;

    setUpAll(() async {
      if (url == null) return;
      media = HermesMediaSource(() => client);
      temp = tempDir('hermes_media_contract');
      final status = (await Dio().get<Map<String, dynamic>>('$url/api/status'))
          .data!;
      final home = status['hermes_home'];
      if (home is String && Directory(home).existsSync()) {
        images = Directory('$home/images')..createSync(recursive: true);
      }
    });

    Future<MediaFailure> failureOf(Future<Object?> call) async {
      try {
        await call;
      } on MediaFetchException catch (e) {
        return e.reason;
      }
      fail('expected a MediaFetchException');
    }

    test('an image in the images folder comes back as a data URL', () async {
      final dir = images;
      if (dir == null) return;
      final file = writeTemp(dir, 'contract-check.png', kTinyPng);
      addTearDown(file.deleteSync);

      expect(await media.image(file.path), kTinyPng);
      final raw = await client.raw.getMediaApiMediaGet(path: file.path);
      expect(
        (raw.data as Map)['data_url'],
        startsWith('data:image/png;base64,'),
      );
    }, skip: skip);

    test('an image elsewhere is refused by /api/media and comes from the '
        'download route', () async {
      final file = writeTemp(temp, 'contract-check.png', kTinyPng);

      await expectLater(
        client.raw.getMediaApiMediaGet(path: file.path),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            403,
          ),
        ),
      );
      expect(await media.image(file.path), kTinyPng);
    }, skip: skip);

    test('a file downloads byte for byte', () async {
      final everyByte = [for (var i = 0; i < 256; i++) i];
      final file = writeTemp(temp, 'contract-check.bin', everyByte);

      expect(await media.file(file.path), everyByte);
    }, skip: skip);

    test('a missing file is reported as missing by both routes', () async {
      final path = '${temp.path}/nothing-here.png';

      expect(await failureOf(media.file(path)), MediaFailure.missing);
      expect(await failureOf(media.image(path)), MediaFailure.missing);
    }, skip: skip);

    test('a file the server keeps private is refused', () async {
      final file = writeTemp(temp, 'auth.json', utf8.encode('{}'));

      expect(await failureOf(media.file(file.path)), MediaFailure.refused);
    }, skip: skip);

    test('a relative path is not a valid download', () async {
      expect(
        await failureOf(media.file('attachments/report.pdf')),
        MediaFailure.failed,
      );
    }, skip: skip);
  });

  // The request bodies below were written from the design (read from the
  // Hermes source), not recorded from a live backend: no `hermes` binary was
  // available when they were written. Run them against a throwaway backend
  // and fix the shapes the first run corrects. They write only to a folder
  // they create in the system temp directory and to chats they create, which
  // the backend keeps until its home is thrown away. Set
  // `HERMES_DEV_FILES_ROOT` to the folder the backend was started with via
  // `HERMES_DASHBOARD_FILES_ROOT` to check the read boundary too.
  group('working directory (no model call)', () {
    late GatewayRpcClient rpc;
    late HermesWorkspacesRepository workspaces;
    late Directory root;
    late String inner;
    final filesRoot = Platform.environment['HERMES_DEV_FILES_ROOT'];

    Map<String, Object?> infoOf(Map<String, Object?> created) =>
        (created['info'] as Map).cast<String, Object?>();

    Future<Map<String, Object?>> create(Map<String, Object?> extra) async {
      final created = await rpc.request('session.create', {
        'profile': 'default',
        'source': 'hermes_app',
        ...extra,
      });
      addTearDown(
        () => rpc
            .request('session.close', {'session_id': created['session_id']})
            .then((_) {}, onError: (Object _) {}),
      );
      return created;
    }

    setUp(() async {
      if (url == null) return;
      rpc = GatewayRpcClient(
        await hermesGatewayConnect(
          baseUrl: url,
          authRequired: false,
          api: client,
        )(),
      );
      addTearDown(rpc.close);
      workspaces = HermesWorkspacesRepository(client.raw, rpc.requestWithin);
      // Under the files root when one is set, so fs/list is not refused for
      // the folders these tests create. The server reports resolved paths,
      // so expectations use the resolved ones too (a temp dir can be a
      // symlink, as on macOS).
      final parent = filesRoot == null
          ? Directory.systemTemp
          : Directory(filesRoot);
      final made = await parent.createTemp('hermes-workdir-');
      addTearDown(() => made.delete(recursive: true));
      root = Directory(made.resolveSymbolicLinksSync());
      inner = (await Directory('${root.path}/inner').create()).path;
      await File('${root.path}/note.txt').writeAsString('x');
    });

    T value<T>(WorkspacesResult<T> result) => switch (result) {
      WorkspacesOk(:final value) => value,
      _ => fail('expected a value, got $result'),
    };

    void failedWith<T>(WorkspacesResult<T> result, WorkspacesFailure kind) =>
        expect(
          result,
          isA<WorkspacesFailed<T>>().having((f) => f.kind, 'kind', kind),
        );

    test('the workspaces catalog has the fields the app reads', () async {
      final raw = (await client.raw.getChatWorkspacesApiChatWorkspacesGet(
        profile: 'default',
      )).data!;
      final body = (raw as Map).cast<String, Object?>();
      expect(body['projects'], isA<List<Object?>>());
      expect(body['repos'], isA<List<Object?>>());
      expect(body['default_cwd'], anyOf(isNull, isA<String>()));
      expect(body['home'], anyOf(isNull, isA<String>()));
      expect(body['scan_enabled'], isA<bool>());

      value(await workspaces.catalog(profile: resolvedProfile('default')));
      failedWith(
        await workspaces.catalog(
          profile: resolvedProfile('contract-check-missing'),
        ),
        WorkspacesFailure.unknownProfile,
      );
    }, skip: skip);

    test('fs/list lists the folders of a temp directory and reports a bad '
        'one in a 200 with error', () async {
      final listing = value(
        await workspaces.listFolders(
          profile: resolvedProfile('default'),
          root.path,
        ),
      );
      expect(listing.folders.map((f) => f.name), ['inner']);

      final raw = (await client.raw.fsListApiFsListGet(
        path: '${root.path}/missing',
        profile: 'default',
      )).data!;
      expect((raw as Map)['error'], 'ENOENT');
      failedWith(
        await workspaces.listFolders(
          profile: resolvedProfile('default'),
          '${root.path}/missing',
        ),
        WorkspacesFailure.notFound,
      );
      failedWith(
        await workspaces.listFolders(
          profile: resolvedProfile('default'),
          '${root.path}/note.txt',
        ),
        WorkspacesFailure.notADirectory,
      );
    }, skip: skip);

    test('fs/list hides what Hermes hides, shows a symlinked folder as a file '
        'and still lists through it; complete.path follows the link', () async {
      await Link('${root.path}/linked').create(inner);
      await Directory('${root.path}/.git').create();
      await Directory('${root.path}/node_modules').create();
      await Directory('${root.path}/.hiddendir').create();
      await File('${root.path}/.env').writeAsString('SECRET=1');
      await File('${root.path}/.dotnote').writeAsString('x');

      final raw =
          ((await client.raw.fsListApiFsListGet(
                    path: root.path,
                    profile: 'default',
                  )).data!
                  as Map)
              .cast<String, Object?>();
      final rows = {
        for (final row in (raw['entries'] as List).cast<Map>())
          row['name'] as String: row.cast<String, Object?>(),
      };
      expect(
        rows.keys,
        containsAll(['inner', 'linked', 'note.txt', '.dotnote', '.hiddendir']),
      );
      for (final hidden in ['.git', 'node_modules', '.env']) {
        expect(rows.keys, isNot(contains(hidden)));
      }
      expect(rows['inner']!['isDirectory'], isTrue);
      expect(rows['linked']!['isDirectory'], isFalse, reason: 'the symlink');
      expect(rows['inner']!['path'], '${root.path}/inner');

      final folders = value(
        await workspaces.listFolders(
          profile: resolvedProfile('default'),
          root.path,
        ),
      ).folders.map((f) => f.name);
      expect(folders, unorderedEquals(['inner', '.hiddendir']));
      // The link's own path lists its target: a file put there shows, with
      // the target's resolved path. It is no folder, so the folder listing
      // stays empty.
      await File('$inner/inside.txt').writeAsString('x');
      final through =
          ((await client.raw.fsListApiFsListGet(
                    path: '${root.path}/linked',
                    profile: 'default',
                  )).data!
                  as Map)
              .cast<String, Object?>();
      expect((through['entries'] as List).cast<Map>().map((e) => e['name']), [
        'inside.txt',
      ]);
      expect(
        value(
          await workspaces.listFolders(
            profile: resolvedProfile('default'),
            '${root.path}/linked',
          ),
        ).folders,
        isEmpty,
      );
      final typed = value(
        await workspaces.complete(
          profile: resolvedProfile('default'),
          '${root.path}/lin',
        ),
      );
      expect(typed.folders.map((s) => s.text), ['${root.path}/linked/']);
    }, skip: skip);

    test('a project made over the gateway is in the catalog with its folders '
        'and a chat started inside it reports it', () async {
      final made = await rpc.request('projects.create', {
        'profile': 'default',
        'name': 'contract-check-project',
        'folders': [root.path, inner],
      });
      final id = ((made['project']! as Map)['id']) as String;
      addTearDown(
        () => rpc
            .request('projects.delete', {'profile': 'default', 'id': id})
            .then((_) {}, onError: (Object _) {}),
      );

      final raw =
          ((await client.raw.getChatWorkspacesApiChatWorkspacesGet(
                    profile: 'default',
                  )).data!
                  as Map)
              .cast<String, Object?>();
      final row = (raw['projects'] as List).cast<Map>().singleWhere(
        (p) => p['id'] == id,
      );
      expect(row['name'], 'contract-check-project');
      expect(row['slug'], isA<String>());
      expect(row['archived'], isFalse);
      expect(row['primary_path'], root.path);
      expect((row['folders'] as List).cast<Map>().map((f) => f['path']), [
        root.path,
        inner,
      ]);
      expect((row['folders'] as List).cast<Map>().first['is_primary'], isTrue);

      final catalog = value(
        await workspaces.catalog(profile: resolvedProfile('default')),
      );
      final project = catalog.projects.singleWhere((p) => p.id == id);
      expect(project.folders.map((f) => f.path), [root.path, inner]);
      expect(project.folders.first.isPrimary, isTrue);

      final created = await create({'cwd': inner, 'cwd_explicit': true});
      final info = infoOf(created);
      expect(info['cwd'], inner);
      expect(info['branch'], isA<String>());
      final bound = (info['project']! as Map).cast<String, Object?>();
      expect(bound['id'], id);
      expect(bound['name'], 'contract-check-project');
      expect(bound['primary_path'], root.path);
    }, skip: skip);

    test('complete.path with an absolute word lists folders', () async {
      final got = value(
        await workspaces.complete(
          profile: resolvedProfile('default'),
          '${root.path}/in',
        ),
      );
      expect(got.folders.map((s) => s.text), ['${root.path}/inner/']);
    }, skip: skip);

    test('a chat created with cwd and cwd_explicit runs there, and a bad cwd '
        'falls back', () async {
      final created = await create({'cwd': root.path, 'cwd_explicit': true});
      expect(infoOf(created)['cwd'], root.resolveSymbolicLinksSync());

      final bad = '${root.path}/does-not-exist';
      final fell = await create({'cwd': bad, 'cwd_explicit': true});
      expect(infoOf(fell)['cwd'], isNot(bad));
    }, skip: skip);

    test('a draft chat can be moved, a relative path is refused, and it has '
        'no stored row yet', () async {
      final created = await create({'cwd': root.path, 'cwd_explicit': true});
      final stored = created['stored_session_id'] as String;

      expect(
        value(
          await workspaces.moveWorkspace(
            profile: resolvedProfile('default'),
            stored,
            inner,
          ),
        ).cwd,
        inner,
      );
      // A draft has no stored row until its first message (the server moves
      // it live: "A draft has no row yet; the live re-home still applies"),
      // so the stored chat reads as gone, not as a chat in the new folder.
      failedWith(
        await workspaces.sessionFolder(
          profile: resolvedProfile('default'),
          stored,
        ),
        WorkspacesFailure.sessionGone,
      );

      // Not through the repository, which would refuse it without asking.
      // The server reads a relative path against its own folder: 4017.
      await expectLater(
        rpc.request('session.workspace.move', {
          'session_key': stored,
          'cwd': 'inner',
          'profile': 'default',
        }),
        throwsA(isA<GatewayRpcException>().having((e) => e.code, 'code', 4017)),
      );
      failedWith(
        await workspaces.moveWorkspace(
          profile: resolvedProfile('default'),
          stored,
          '${root.path}/missing',
        ),
        WorkspacesFailure.notFound,
      );
      failedWith(
        await workspaces.moveWorkspace(
          profile: resolvedProfile('default'),
          '20200101_000000_ffffff',
          inner,
        ),
        WorkspacesFailure.sessionGone,
      );
      failedWith(
        await workspaces.moveWorkspace(
          stored,
          inner,
          profile: resolvedProfile('contract-check-missing'),
        ),
        WorkspacesFailure.unknownProfile,
      );
      // Outside a repository the answer's branch and git_repo_root are empty
      // strings, which the app reads as none; inside one (a temp folder under
      // a checkout) they name it.
      String? ancestor;
      for (var d = root; d.parent.path != d.path; d = d.parent) {
        if (Directory('${d.path}/.git').existsSync()) {
          ancestor = d.path;
          break;
        }
      }
      final rawMoved = await rpc.request('session.workspace.move', {
        'session_key': stored,
        'cwd': root.path,
        'profile': 'default',
      });
      expect(rawMoved['cwd'], root.path);
      final rawRoot = rawMoved['git_repo_root']! as String;
      final rawBranch = rawMoved['branch']! as String;
      final moved = value(
        await workspaces.moveWorkspace(
          profile: resolvedProfile('default'),
          stored,
          root.path,
        ),
      );
      if (ancestor == null) {
        expect(rawRoot, isEmpty);
        expect(rawBranch, isEmpty);
        expect(moved.gitRepoRoot, isNull);
        expect(moved.branch, isNull);
      } else {
        expect(rawRoot, ancestor);
        expect(moved.gitRepoRoot, ancestor);
      }
    }, skip: skip);

    test('a hermes_app chat created with no cwd runs in the folder the '
        'server starts a chat in, and has no stored row until its first '
        'message', () async {
      final created = await create({});
      // Since 0.23 a chat with no folder starts in the serving process's
      // folder, which `GET /api/fs/default-cwd` (terminal.cwd, else home)
      // does not report and a test cannot know. What the app relies on is a
      // folder it can show, and the stored row once the chat has a message.
      expect(infoOf(created)['cwd'], startsWith('/'));
      // The stored folder after a first message is read in the scripted-model
      // group below.
      failedWith(
        await workspaces.sessionFolder(
          profile: resolvedProfile('default'),
          created['stored_session_id'] as String,
        ),
        WorkspacesFailure.sessionGone,
      );
    }, skip: skip);

    test('with the files root set, outside answers 403 with the boundary '
        'detail and inside lists', () async {
      final base = filesRoot!;
      final outside = Directory(base).parent.path;
      try {
        await client.raw.fsListApiFsListGet(path: outside, profile: 'default');
        fail('expected a 403 outside the files root');
      } on DioException catch (e) {
        expect(e.response?.statusCode, 403);
        final detail = (e.response?.data as Map)['detail'] as String;
        expect(
          detail.toLowerCase(),
          contains('path is outside the managed read boundary'),
        );
      }
      value(
        await workspaces.listFolders(profile: resolvedProfile('default'), base),
      );
      failedWith(
        await workspaces.listFolders(
          profile: resolvedProfile('default'),
          outside,
        ),
        WorkspacesFailure.outsideBoundary,
      );
    }, skip: skip ?? (filesRoot == null ? 'set HERMES_DEV_FILES_ROOT' : null));
  });

  group('attachments over the gateway (no model call)', () {
    late GatewayRpcClient rpc;
    late String sessionId;

    setUp(() async {
      if (url == null) return;
      rpc = GatewayRpcClient(
        await hermesGatewayConnect(
          baseUrl: url,
          authRequired: false,
          api: client,
        )(),
      );
      addTearDown(rpc.close);
      sessionId =
          (await rpc.request('session.create', const {}))['session_id']
              as String;
    });

    test('subagent.list answers rows the app parses, for a session with none '
        '(read-only: nothing is stopped or steered)', () async {
      final answer = await rpc.request('subagent.list', {
        'session_id': sessionId,
      });
      final list = parseAgentList(answer);
      expect(list, isNotNull);
      expect(list!.agents, isEmpty);
      expect(list.delegations, isEmpty);
      // A runtime id this connection does not hold is refused, not listed.
      await expectLater(
        rpc.request('subagent.list', {'session_id': 'not-a-session'}),
        throwsA(isA<GatewayRpcException>().having((e) => e.code, 'code', 4001)),
      );
    }, skip: skip);

    test(
      'process.list answers rows the app parses, for a session with none '
      '(read-only: nothing is killed, and process.stop is never sent)',
      () async {
        // `process.list` waits for the session's agent; 5032 says it is still
        // starting, which the app reads as a quiet failed read.
        Map<String, Object?>? answer;
        try {
          answer = await rpc.request('process.list', {'session_id': sessionId});
        } on GatewayRpcException catch (error) {
          expect(error.code, 5032);
        }
        if (answer != null) {
          final list = parseProcessList(answer);
          expect(list, isNotNull);
          expect(list!.processes, isEmpty);
        }
        await expectLater(
          rpc.request('process.list', {'session_id': 'not-a-session'}),
          throwsA(
            isA<GatewayRpcException>().having((e) => e.code, 'code', 4001),
          ),
        );
      },
      skip: skip,
    );

    const liveStatuses = {
      'idle',
      'starting',
      'waiting',
      'working',
      'streaming',
      'resuming',
    };

    for (final params in [
      const <String, Object?>{},
      const <String, Object?>{'profile': 'default'},
    ]) {
      test('live sessions list as background refresh reads them '
          '(params: $params)', () async {
        final listed = await rpc.request('session.active_list', params);
        final rows = (listed['sessions'] as List).cast<Map<String, dynamic>>();
        for (final row in rows) {
          expect(row['id'], isA<String>());
          expect(row['session_key'], isA<String>());
          expect(row['title'], isA<String>());
          expect(row['last_active'], isA<num>());
          expect(liveStatuses, contains(row['status']));
        }
        expect(rows.map((row) => row['id']), contains(sessionId));
      }, skip: skip);
    }

    test('a session is listed from a fresh socket once the one that made it '
        'is gone, which is how a background run finds it', () async {
      final made = GatewayRpcClient(
        await hermesGatewayConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
        )(),
      );
      final created = await made.request('session.create', const {});
      final id = created['session_id'] as String;
      await made.close();

      final fresh = GatewayRpcClient(
        await hermesGatewayConnect(
          baseUrl: url,
          authRequired: false,
          api: client,
        )(),
      );
      addTearDown(fresh.close);
      final listed = await fresh.request('session.active_list', const {});

      final row = [
        for (final row in listed['sessions'] as List)
          if ((row as Map)['id'] == id) row.cast<String, Object?>(),
      ].singleOrNull;
      expect(row, isNotNull, reason: 'the session outlives its socket');
      if (created['stored_session_id'] case final String stored) {
        expect(row!['session_key'], stored);
      }
      expect(row!['status'], isIn(liveStatuses));
    }, skip: skip);

    test('approvals are asked by the runtime session id', () async {
      final Map<String, Object?> pending;
      try {
        pending = await rpc.request('approval.pending', {
          'session_id': sessionId,
          'profile': 'default',
        });
      } on GatewayRpcException catch (error) {
        // A backend with no provider cannot build the agent that holds them;
        // background refresh then reads the session as waiting on something.
        if (error.code == 5032) {
          markTestSkipped('needs a provider configured in the backend');
          return;
        }
        rethrow;
      }
      expect(pending['approvals'], isEmpty);
    }, skip: skip);

    test('an image is queued on the session and can be taken off', () async {
      final attached = await rpc.request('image.attach_bytes', {
        'session_id': sessionId,
        'content_base64': base64Encode(kTinyPng),
        'filename': 'contract.png',
      });

      expect(attached['attached'], isTrue);
      expect(attached['path'], isA<String>());
      expect(attached['count'], 1);

      final detached = await rpc.request('image.detach', {
        'session_id': sessionId,
        'path': attached['path'],
      });
      expect(detached['detached'], isTrue);
      expect(detached['count'], 0);
    }, skip: skip);

    test('a file is staged and answered with an @file reference', () async {
      final attached = await rpc.request('file.attach', {
        'session_id': sessionId,
        'name': 'contract.txt',
        'data_url': 'data:text/plain;base64,${base64Encode(utf8.encode('hi'))}',
      });

      expect(attached['attached'], isTrue);
      expect(attached['ref_text'], startsWith('@file:'));
    }, skip: skip);

    test(
      'a file that is not an image is refused as one with code 4016',
      () async {
        await expectLater(
          rpc.request('image.attach_bytes', {
            'session_id': sessionId,
            'content_base64': base64Encode(utf8.encode('hi')),
            'filename': 'notes.txt',
          }),
          throwsA(
            isA<GatewayRpcException>().having((e) => e.code, 'code', 4016),
          ),
        );
      },
      skip: skip,
    );

    test('an unknown method answers with the method-not-found code', () async {
      await expectLater(
        rpc.request('image.attach_nothing', {'session_id': sessionId}),
        throwsA(
          isA<GatewayRpcException>().having(
            (e) => e.code,
            'code',
            kGatewayMethodNotFound,
          ),
        ),
      );
    }, skip: skip);

    test('the transport refuses an oversized file before any prompt', () async {
      final transport = HermesGatewayTransport(
        connect: hermesGatewayConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
        ),
      );
      addTearDown(transport.close);

      final events = transport.send(
        text: 'never sent',
        attachments: [
          OutgoingAttachment(
            name: 'huge.bin',
            kind: AttachmentKind.file,
            read: () async => Uint8List(kMaxAttachmentBytes + 1),
          ),
        ],
      );

      await expectLater(
        events,
        emitsInOrder([
          isA<ThreadBound>(),
          // The real server reports where it started the chat (`info.cwd`),
          // so a WorkspaceBound may come before the refusal.
          emitsThrough(emitsError(isA<AttachmentException>())),
        ]),
      );
    }, skip: skip);
  });

  test(
    'an image and a file sent with a message come back as attachments',
    () async {
      final transport = HermesGatewayTransport(
        connect: hermesGatewayConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
        ),
      );
      addTearDown(transport.close);

      final events = await transport
          .send(
            text: 'Reply with the single word: pong. Use no tools.',
            attachments: [
              OutgoingAttachment(
                name: 'dot.png',
                kind: AttachmentKind.image,
                mimeType: 'image/png',
                read: () async => kTinyPng,
              ),
              OutgoingAttachment(
                name: 'note.txt',
                kind: AttachmentKind.file,
                mimeType: 'text/plain',
                read: () async => Uint8List.fromList(utf8.encode('hello')),
              ),
            ],
          )
          .toList();
      final bound = events.first as ThreadBound;
      expect((events.last as ReplyCompleted).failed, isFalse);

      final stored = (await HermesChatRepository(client.raw).loadMessages(
        bound.threadId,
      )).firstWhere((m) => m.role == ChatRole.user);

      expect(stored.content, 'Reply with the single word: pong. Use no tools.');
      expect(stored.attachments.map((a) => (a.name.endsWith('.png'), a.kind)), [
        (true, AttachmentKind.image),
        (false, AttachmentKind.file),
      ]);
      expect(stored.attachments.last.name, 'note.txt');
    },
    skip: modelSkip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'the gateway streams a reply and continues the thread it created',
    () async {
      final transport = HermesGatewayTransport(
        connect: hermesGatewayConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
        ),
      );
      addTearDown(transport.close);

      final first = await transport
          .send(text: 'Reply with the single word: pong. Use no tools.')
          .toList();

      final bound = first.first as ThreadBound;
      expect(first.whereType<ReplyStarted>(), isNotEmpty);
      final completed = first.last as ReplyCompleted;
      expect(completed.failed, isFalse);
      expect(completed.text.toLowerCase(), contains('pong'));
      expect(first.whereType<ReplyDelta>(), isNotEmpty);

      final threads = await HermesChatRepository(client.raw).loadThreads();
      expect(threads.map((t) => t.id), contains(bound.threadId));

      final second = await transport
          .send(threadId: bound.threadId, text: 'Now say: ping')
          .toList();

      expect(second.whereType<ThreadBound>(), isEmpty);
      expect((second.last as ReplyCompleted).failed, isFalse);
    },
    skip: modelSkip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  group('the gateway stream the transport relies on (model calls)', () {
    const pong = 'Reply with the single word: pong. Use no tools.';
    const counting = 'Count from 1 to 40, one number per line. Use no tools.';

    Future<_GatewayTap> open() async {
      final tap = _GatewayTap(
        GatewayRpcClient(
          await hermesGatewayConnect(
            baseUrl: url!,
            authRequired: false,
            api: client,
          )(),
        ),
      );
      addTearDown(tap.close);
      return tap;
    }

    test(
      'a turn sends session.info running false after message.complete, and '
      'every event frame carries a rising seq',
      () async {
        final tap = await open();
        final session = await tap.rpc.request('session.create', {});
        final sid = session['session_id'] as String;

        final submit = await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': pong,
        });
        await tap.until(
          () => tap.idleAfterComplete(sid),
          'session.info {running: false} after message.complete',
        );

        expect(submit['status'], 'streaming');
        final types = tap.types(sid);
        expect(types, contains('message.complete'));
        expect(
          tap
              .eventsOf(sid)
              .lastIndexWhere(
                (e) =>
                    e.type == 'session.info' && e.payload['running'] == false,
              ),
          greaterThan(types.lastIndexOf('message.complete')),
        );
        final seqs = [for (final e in tap.eventsOf(sid)) e.seq];
        expect(seqs, everyElement(isA<int>()));
        expect(seqs, orderedEquals([...seqs]..sort()));
        expect(seqs.toSet(), hasLength(seqs.length));
      },
      skip: modelSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'a session lists under its stored id while it runs, and its finished '
      'reply is the newest stored message',
      () async {
        final tap = await open();
        final session = await tap.rpc.request('session.create', {});
        final sid = session['session_id'] as String;
        final stored = session['stored_session_id'] as String;
        await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': counting,
        });
        await tap.until(
          () => tap.types(sid).contains('message.start'),
          'message.start',
        );

        Future<Map<String, Object?>?> listed() async {
          final answer = await tap.rpc.request('session.active_list', {});
          return [
            for (final row in (answer['sessions'] as List))
              if ((row as Map)['id'] == sid) row.cast<String, Object?>(),
          ].firstOrNull;
        }

        final running = await listed();
        expect(running, isNotNull);
        expect(running!['session_key'], stored);
        expect(running['status'], isIn(['starting', 'working', 'streaming']));

        await tap.until(
          () => tap.idleAfterComplete(sid),
          'session.info {running: false} after message.complete',
        );

        // Background refresh announces a reply only when its session is listed
        // with its turn ended.
        final finished = await listed();
        expect(finished?['status'], 'idle');
        final page = await HermesChatRepository(client.raw)
            .loadMessagePage(stored, limit: 5);
        expect(page.messages.last.role, ChatRole.assistant);
        expect(page.messages.last.content.trim(), isNotEmpty);
      },
      skip: modelSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'session.events.since after a forced socket close returns the missed '
      'seqs',
      () async {
        final first = await open();
        final session = await first.rpc.request('session.create', {});
        final sid = session['session_id'] as String;
        final stored = session['stored_session_id'] as String;
        await first.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': counting,
        });
        await first.until(
          () => first.types(sid).contains('message.start'),
          'message.start',
        );
        final lastSeen = first.eventsOf(sid).last.seq!;
        // The socket, not the server: the turn goes on without a listener.
        await first.close();

        final second = await open();
        final resumed = await second.rpc.request('session.resume', {
          'session_id': stored,
        });
        expect(resumed['session_id'], sid);
        final since = await second.rpc.request('session.events.since', {
          'session_id': sid,
          'last_seen': lastSeen,
        });

        expect(since['truncated'], isNot(true));
        expect(since['epoch'], isA<String>());
        final replayed = [
          for (final event in since['events'] as List)
            (event as Map)['seq'] as int,
        ];
        expect(replayed, isNotEmpty);
        expect(replayed.first, lastSeen + 1);
        expect(replayed, [
          for (var i = 0; i < replayed.length; i++) lastSeen + 1 + i,
        ]);
        expect(since['latest_seq'], greaterThanOrEqualTo(replayed.last));
      },
      skip: modelSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'a queued prompt sent right after a completion is queued or started, '
      'never folded into the turn',
      () async {
        final tap = await open();
        final session = await tap.rpc.request('session.create', {});
        final sid = session['session_id'] as String;
        await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': pong,
        });
        await tap.until(
          () => tap.types(sid).contains('message.complete'),
          'message.complete',
        );

        final submit = await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Reply with the single word: ping. Use no tools.',
          'queued': true,
        });
        expect(submit['status'], anyOf('queued', 'streaming'));
        await tap.until(
          () =>
              tap.types(sid).where((t) => t == 'message.complete').length >= 2,
          'the second message.complete',
        );
      },
      skip: modelSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });

  test(
    'the gateway creates and resumes sessions in the profile it is given',
    () async {
      final profiles = HermesProfilesRepository(client.raw);
      final active = (await profiles.loadActive()).active;
      final transport = HermesGatewayTransport(
        connect: hermesGatewayConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
        ),
      );
      addTearDown(transport.close);

      final first = await transport
          .send(profile: active, text: 'Reply with the single word: pong.')
          .toList();
      final bound = first.first as ThreadBound;
      expect((first.last as ReplyCompleted).failed, isFalse);

      final listed = await HermesChatRepository(client.raw)
          .loadThreads(profile: active);
      expect(listed.map((t) => t.id), contains(bound.threadId));

      final second = await transport
          .send(threadId: bound.threadId, profile: active, text: 'Say: ping')
          .toList();
      expect((second.last as ReplyCompleted).failed, isFalse);
    },
    skip: modelSkip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('a platform\'s setup can be saved, shows as set without its value, '
      'and cleared again', () async {
    final repository = HermesMessagingRepository(client.raw);
    Future<HermesMessagingEnvVar> tokenVar() async => (await repository.load())
        .firstWhere((b) => b.id == 'telegram')
        .envVars
        .firstWhere((v) => v.key == 'TELEGRAM_BOT_TOKEN');
    if ((await tokenVar()).isSet) {
      markTestSkipped('a Telegram token is already set on this backend');
      return;
    }
    final value = '123456789:${'a' * 35}';

    try {
      await repository.saveSetup(
        'telegram',
        env: {'TELEGRAM_BOT_TOKEN': value},
      );
      final saved = await tokenVar();
      expect(saved.isSet, isTrue);
      expect(saved.redactedValue, isNot(value));
    } finally {
      await repository.saveSetup('telegram', clear: ['TELEGRAM_BOT_TOKEN']);
    }
    expect((await tokenVar()).isSet, isFalse);
  }, skip: skip);

  test('a value the dashboard refuses comes back with the reason', () async {
    final repository = HermesMessagingRepository(client.raw);

    await expectLater(
      repository.saveSetup('telegram', env: {'TELEGRAM_BOT_TOKEN': 'abc'}),
      throwsA(
        isA<MessagingSetupRejected>().having(
          (e) => e.message,
          'message',
          contains('bot token'),
        ),
      ),
    );
  }, skip: skip);

  test('an unknown Telegram pairing is reported as such', () async {
    final repository = HermesMessagingRepository(client.raw);

    await expectLater(
      repository.telegramPairingStatus('no-such-pairing'),
      throwsA(isA<MessagingSetupRejected>()),
    );
  }, skip: skip);

  // Start would spawn the Baileys bridge on the backend (it reaches
  // WhatsApp's servers) and apply would save settings and restart the
  // messaging gateway, so neither is called against a shared backend. Both
  // probes below spawn nothing.
  test('an unknown WhatsApp pairing is reported as gone, not as an old '
      'server', () async {
    final repository = HermesMessagingRepository(client.raw);

    // A route-missing 404 also reads recordGone, so the detail tells the two
    // apart: only this server answers "setup session was not found".
    await expectLater(
      repository.whatsAppPairingStatus(
        const WhatsAppPairingId('no-such-pairing'),
      ),
      throwsA(
        isA<WhatsAppPairingFailure>().having(
          (e) => e.kind,
          'kind',
          WhatsAppPairingFailureKind.recordGone,
        ),
      ),
    );
    await expectLater(
      client.raw
          .getWhatsappOnboardingStatusApiMessagingWhatsappOnboardingPairingIdGet(
            pairingId: 'no-such-pairing',
          ),
      throwsA(
        isA<DioException>()
            .having((e) => e.response?.statusCode, 'status', 404)
            .having(
              (e) => (e.response?.data as Map?)?['detail'],
              'detail',
              startsWith('WhatsApp setup session was not found'),
            ),
      ),
    );
  }, skip: skip);

  test('cancelling an unknown WhatsApp pairing is accepted, and spawns '
      'nothing', () async {
    final repository = HermesMessagingRepository(client.raw);

    await repository.cancelWhatsAppPairing(
      const WhatsAppPairingId('no-such-pairing'),
    );
  }, skip: skip);

  test('Telegram user ids that are not numeric are refused before anything is '
      'saved', () async {
    final repository = HermesMessagingRepository(client.raw);

    await expectLater(
      repository.applyTelegramPairing('no-such-pairing', ['abc']),
      throwsA(
        isA<MessagingSetupRejected>().having(
          (e) => e.message,
          'message',
          contains('numeric'),
        ),
      ),
    );
  }, skip: skip);

  test(
    'a Telegram pairing starts, waits for the user and can be cancelled',
    () async {
      final repository = HermesMessagingRepository(client.raw);

      final pairing = await repository.startTelegramPairing();
      final status = await repository.telegramPairingStatus(pairing.id);
      await repository.cancelTelegramPairing(pairing.id);

      expect(Uri.parse(pairing.deepLink).host, 't.me');
      expect(status.ready, isFalse);
    },
    skip: Platform.environment['HERMES_DEV_TELEGRAM_PAIRING'] == null
        ? 'set HERMES_DEV_TELEGRAM_PAIRING to run (contacts the hosted setup '
              'service)'
        : skip,
  );

  test('platforms describe their setup variables', () async {
    final bots = await HermesMessagingRepository(client.raw).load();

    final token = bots
        .firstWhere((b) => b.id == 'telegram')
        .envVars
        .firstWhere((v) => v.key == 'TELEGRAM_BOT_TOKEN');
    expect(token.label, isNotEmpty);
    expect(token.required, isTrue);
    expect(token.isPassword, isTrue);
    final vars = bots.expand((b) => b.envVars);
    expect(vars.every((v) => v.isSet || v.redactedValue == null), isTrue);
  }, skip: skip);

  group('scheduled tasks', () {
    test('the cron routes answer and list their delivery targets', () async {
      final cron = HermesCronRepository(client.raw);

      expect(await cron.isAvailable(), isTrue);
      final targets = await cron.deliveryTargets();

      expect(targets.first.id, 'local');
    }, skip: skip);

    test('a job can be created, read, paused, resumed and deleted', () async {
      final cron = HermesCronRepository(client.raw);
      final created = await client.raw.createCronJobApiCronJobsPost(
        cronJobCreate: CronJobCreate(
          schedule: 'every 6h',
          prompt: 'contract test, never run',
          name: 'contract-test',
          paused: true,
        ),
      );
      final job = CronJob.fromJson(created.data)!;
      try {
        expect(job.state, CronJobState.paused);
        expect(job.scheduleDisplay, isNotEmpty);
        expect(job.profile, isNotNull);

        final listed = await cron.listJobs(profile: job.profile);
        expect(listed.any((j) => j.id == job.id), isTrue);
        final read = await cron.getJob(job.id, profile: job.profile);
        expect(read.name, 'contract-test');
        expect(read.scheduleKind, 'interval');

        await cron.resume(job.id, profile: job.profile);
        final resumed = await cron.getJob(job.id, profile: job.profile);
        expect(resumed.isPaused, isFalse);
        expect(resumed.nextRunAt, isNotNull);

        await cron.pause(job.id, profile: job.profile);
        expect(
          (await cron.getJob(job.id, profile: job.profile)).isPaused,
          isTrue,
        );
        expect(await cron.listRuns(job.id, profile: job.profile), isEmpty);
      } finally {
        await cron.delete(job.id, profile: job.profile);
      }
      final gone = cron.getJob(job.id, profile: job.profile);
      await expectLater(
        gone,
        throwsA(
          isA<CronException>().having((e) => e.isNotFound, '404', isTrue),
        ),
      );
    }, skip: skip);

    test('blueprints describe their slots and create a job', () async {
      final cron = HermesCronRepository(client.raw);

      final blueprints = await cron.blueprints();

      expect(blueprints, isNotEmpty);
      expect(
        blueprints.every(
          (b) => b.title.isNotEmpty && b.scheduleHuman.isNotEmpty,
        ),
        isTrue,
      );
      final blueprint = blueprints.firstWhere(
        (b) => b.key == 'custom-reminder',
      );
      expect(blueprint.fields, isNotEmpty);
      final values = <String, Object>{
        for (final f in blueprint.fields)
          if (f.defaultValue != null) f.name: f.defaultValue.toString(),
        'deliver': 'local',
      };
      final job = await cron.instantiate(blueprint.key, values);
      try {
        expect(job.id, isNotEmpty);
        expect(job.deliver, 'local');
        expect(job.profile, isNotNull);
      } finally {
        await cron.delete(job.id, profile: job.profile);
      }
    }, skip: skip);

    test('a blueprint the server refuses names the slot in a 422', () async {
      final cron = HermesCronRepository(client.raw);

      await expectLater(
        cron.instantiate('morning-brief', {'time': '25:99'}),
        throwsA(
          isA<CronException>()
              .having((e) => e.status, 'status', 422)
              .having((e) => e.message, 'message', contains('time')),
        ),
      );
    }, skip: skip);

    test('a job can be edited by diff and its schedule read back', () async {
      final cron = HermesCronRepository(client.raw);
      final draft = JobDraft(
        name: 'contract-edit',
        prompt: 'contract test, never run',
        spec: const WeeklySpec({1, 4}, 9, 30),
        paused: true,
      );
      final job = await cron.createJob(draft);
      try {
        expect(job.scheduleWords, 'Mon, Thu at 09:30');
        expect(ScheduleSpec.fromJob(job).toSchedule(), '30 9 * * 1,4');

        final updated = await cron.updateJob(job.id, {
          'prompt': 'changed',
          'schedule': const EverySpec(6, EveryUnit.hours).toSchedule(),
        }, profile: job.profile);

        expect(updated.prompt, 'changed');
        expect(updated.scheduleWords, 'Every 6 hours');
        expect(updated.name, 'contract-edit');
        expect(updated.isPaused, isTrue);

        final cleared = await cron.updateJob(job.id, {
          'model': '',
        }, profile: job.profile);
        expect(cleared.model, isNull);
      } finally {
        await cron.delete(job.id, profile: job.profile);
      }
    }, skip: skip);

    test('a one-shot in UTC is accepted', () async {
      final cron = HermesCronRepository(client.raw);
      final at = DateTime.now().add(const Duration(days: 30));
      final job = await cron.createJob(
        JobDraft(
          prompt: 'contract test, never run',
          spec: OnceSpec(at),
          paused: true,
        ),
      );
      try {
        expect(job.scheduleKind, 'once');
        expect(job.scheduleRunAt?.difference(at).inMinutes.abs(), lessThan(2));
      } finally {
        await cron.delete(job.id, profile: job.profile);
      }
    }, skip: skip);

    test('a job with nothing running has nothing to cancel', () async {
      final cron = HermesCronRepository(client.raw);
      final job = await cron.createJob(
        JobDraft(
          name: 'contract-cancel',
          prompt: 'contract test, never run',
          spec: const EverySpec(6, EveryUnit.hours),
          paused: true,
        ),
      );
      try {
        final answer = await cron.cancelRun(job.id, profile: job.profile);
        expect(answer.cancelled, isFalse);
        expect(await cron.listRuns(job.id, profile: job.profile), isEmpty);
      } finally {
        await cron.delete(job.id, profile: job.profile);
      }
    }, skip: skip);

    test('catch_up is stored and changed', () async {
      final cron = HermesCronRepository(client.raw);
      final job = await cron.createJob(
        JobDraft(
          name: 'contract-catch-up',
          prompt: 'contract test, never run',
          spec: const EverySpec(24, EveryUnit.hours),
          paused: true,
          catchUp: true,
        ),
      );
      try {
        expect(job.catchUp, isTrue);
        final off = await cron.updateJob(job.id, {
          'catch_up': false,
        }, profile: job.profile);
        expect(off.catchUp, isFalse);
      } finally {
        await cron.delete(job.id, profile: job.profile);
      }
    }, skip: skip);
  });

  group('kanban', () {
    const title = 'contract test task';

    Future<KanbanTask?> findTask(KanbanRepository repository) async {
      final board = await repository.loadBoard();
      return [for (final c in board.columns) ...c.tasks]
          .where((t) => t.title == title)
          .firstOrNull;
    }

    Future<void> cleanUp(KanbanRepository repository) async {
      final task = await findTask(repository);
      if (task != null) await repository.deleteTask(task.id);
    }

    test('the bundled plugin is reported as on', () async {
      expect(
        await HermesPluginsRepository(client.raw).isKanbanEnabled(),
        isTrue,
      );
    }, skip: skip);

    test(
      'model options carry the fields the task model picker reads',
      () async {
        final raw =
            (await client.raw.modelOptionsApiPluginsKanbanModelOptionsGet())
                    .data!
                as Map<String, dynamic>;
        expect(raw['providers'], isA<List<dynamic>>());
        for (final row
            in (raw['providers'] as List).cast<Map<String, dynamic>>()) {
          expect(row['slug'], isA<String>());
          expect(row['label'], isA<String>());
          expect(row['models'], isA<List<dynamic>>());
        }

        final options = await KanbanRepository(client).loadModelOptions();
        expect(
          options.providers.length,
          (raw['providers'] as List).length,
          reason: 'the plugin lists only providers with models',
        );
      },
      skip: skip,
    );

    test('the board and the board list parse', () async {
      final repository = KanbanRepository(client);

      final board = await repository.loadBoard();
      final boards = await repository.listBoards();

      expect(board.columns.map((c) => c.name), containsAll(kanbanStatuses));
      expect(boards, isNotEmpty);
      expect(boards.any((b) => b.isCurrent), isTrue);
    }, skip: skip);

    test('a task can be created, changed, commented on and deleted', () async {
      final repository = KanbanRepository(client);
      await cleanUp(repository);
      addTearDown(() => cleanUp(repository));

      await repository.createTask(title: title, body: 'from the app');
      final created = await findTask(repository);
      expect(created, isNotNull);

      await repository.addComment(created!.id, 'hello');
      await repository.updateTask(
        created.id,
        status: 'blocked',
        blockReason: 'waiting',
      );
      final detail = await repository.loadTask(created.id);

      expect(detail.task.title, title);
      expect(detail.task.body, 'from the app');
      expect(detail.task.status, 'blocked');
      expect(detail.comments.map((c) => c.body), contains('hello'));
      expect(detail.events, isNotEmpty);

      await repository.deleteTask(created.id);
      expect(await findTask(repository), isNull);
    }, skip: skip);

    test('a task\'s model override is set, reported and cleared', () async {
      final repository = KanbanRepository(client);
      await cleanUp(repository);
      addTearDown(() => cleanUp(repository));

      // Triage keeps the dispatcher away, so the made-up model never runs.
      await repository.createTask(
        title: title,
        triage: true,
        model: const ModelChoice('contract', 'contract-model', effort: 'high'),
      );
      final id = (await findTask(repository))!.id;
      final set = (await repository.loadTask(id)).task;
      await repository.updateTask(id, clearModel: true);
      final modelCleared = (await repository.loadTask(id)).task;
      await repository.bulkUpdate([id], clearEffort: true);
      final cleared = (await repository.loadTask(id)).task;

      expect(set.modelOverride, 'contract-model');
      expect(set.providerOverride, 'contract');
      expect(set.reasoningEffort, 'high');
      expect(modelCleared.modelOverride, isNull);
      expect(modelCleared.providerOverride, isNull);
      expect(modelCleared.reasoningEffort, 'high');
      expect(cleared.reasoningEffort, isNull);
    }, skip: skip);

    test(
      'an attachment can be uploaded, downloaded byte for byte and removed',
      () async {
        final repository = KanbanRepository(client);
        await cleanUp(repository);
        addTearDown(() => cleanUp(repository));
        await repository.createTask(title: title);
        final task = (await findTask(repository))!;
        final bytes = Uint8List.fromList([0, 255, 128, 10, 13, 200, 1, 2]);

        await repository.uploadAttachment(task.id, 'contract.bin', bytes);
        final attached = (await repository.loadTask(task.id)).attachments;
        final downloaded = await repository.downloadAttachment(
          attached.single.id,
        );
        await repository.removeAttachment(attached.single.id);

        expect(attached.single.filename, 'contract.bin');
        expect(attached.single.size, bytes.length);
        expect(downloaded, bytes);
        expect((await repository.loadTask(task.id)).attachments, isEmpty);
      },
      skip: skip,
    );

    test(
      'home channels parse, and a missing one is refused with a reason',
      () async {
        final repository = KanbanRepository(client);
        await cleanUp(repository);
        addTearDown(() => cleanUp(repository));
        await repository.createTask(title: title);
        final task = (await findTask(repository))!;

        final channels = await repository.loadHomeChannels(task.id);

        // The throwaway backend has no messenger configured.
        expect(channels, isA<List<KanbanHomeChannel>>());
        if (channels.isEmpty) {
          expect(
            repository.setHomeSubscription(
              task.id,
              'telegram',
              subscribed: true,
            ),
            throwsA(isA<KanbanException>()),
          );
        }
      },
      skip: skip,
    );

    test('an estimate parses', () async {
      final repository = KanbanRepository(client);
      await cleanUp(repository);
      addTearDown(() => cleanUp(repository));
      await repository.createTask(title: title);
      final task = (await findTask(repository))!;

      final estimate = await repository.estimateTask(task.id);

      expect(estimate.ok ? estimate.tokens : estimate.reason, isNotNull);
    }, skip: modelSkip);

    test('the active workers parse', () async {
      final workers = await KanbanRepository(client).loadActiveWorkers();

      expect(workers, isA<List<KanbanWorker>>());
    }, skip: skip);

    test(
      'a board can be exported, imported under a new name and removed',
      () async {
        final repository = KanbanRepository(client);
        const slug = 'contract-export';
        addTearDown(() async {
          for (final s in [slug, '$slug-2']) {
            try {
              await repository.removeBoard(s, hardDelete: true);
            } on Object catch (_) {}
          }
        });
        await repository.createBoard(slug: slug, name: 'Contract export');

        final exported = await repository.exportBoard(slug);
        final imported = await repository.importBoard(
          exported.archive,
          slug: slug,
        );

        expect(exported.archive, isNotEmpty);
        expect(exported.size, greaterThan(0));
        expect(imported.board, isNotEmpty);
        expect(imported.board, isNot(slug));
        expect(imported.renamed, isTrue);
        final boards = await repository.listBoards();
        expect(boards.map((b) => b.slug), containsAll([slug, imported.board]));
      },
      skip: skip,
    );

    test('a refused change carries the plugin\'s reason', () async {
      final repository = KanbanRepository(client);

      expect(
        repository.updateTask('t_missing', status: 'running'),
        throwsA(isA<KanbanException>()),
      );
    }, skip: skip);

    test('the orchestration settings parse', () async {
      final settings = await KanbanRepository(client).loadOrchestration();

      expect(settings.activeProfile, isNotEmpty);
    }, skip: skip);

    test('the event stream announces a new task', () async {
      final repository = KanbanRepository(client);
      await cleanUp(repository);
      addTearDown(() => cleanUp(repository));
      final since = (await repository.loadBoard()).latestEventId;
      final channel = await hermesSocketConnect(
        baseUrl: url!,
        authRequired: false,
        api: client,
        path: '/api/plugins/kanban/events',
      )({'since': '$since'});

      final frame = channel.stream.first.timeout(const Duration(seconds: 15));
      await repository.createTask(title: title);
      final data = jsonDecode(await frame) as Map;
      await channel.sink.close();

      expect(data['events'], isNotEmpty);
      expect(data['cursor'], greaterThan(since));
    }, skip: skip);
  });

  group('MCP servers', () {
    late HermesMcpRepository repository;
    late HttpServer mcp;
    late String mcpUrl;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final added = <String>[];

    setUpAll(() async {
      if (url == null) return;
      repository = HermesMcpRepository(client.raw);
      mcp = await _serveMinimalMcp();
      mcpUrl = 'http://127.0.0.1:${mcp.port}/mcp';
    });

    tearDownAll(() async {
      if (url == null) return;
      await mcp.close(force: true);
    });

    tearDown(() async {
      for (final name in added) {
        try {
          await repository.removeServer(name);
        } on DioException catch (e) {
          if (!isMcpNotFound(e)) rethrow;
        }
      }
      added.clear();
    });

    Future<String> add(
      String label, {
      String? url,
      String? command,
      List<String> args = const [],
      Map<String, String> env = const {},
      String? auth,
    }) async {
      final name = 'contract-check-$label-$stamp';
      await client.raw.addMcpServerApiMcpServersPost(
        mCPServerCreate: MCPServerCreate(
          name: name,
          url: url,
          command: command,
          args: args,
          env: env,
          auth: auth,
        ),
      );
      added.add(name);
      return name;
    }

    Future<HermesMcpServer> listed(String name) async =>
        (await repository.loadServers()).firstWhere((s) => s.name == name);

    test('the list parses remote and command servers, and drops env', () async {
      final remote = await add('remote', url: mcpUrl, auth: 'oauth');
      final command = await add(
        'command',
        command: 'echo',
        args: ['hello', 'world'],
        env: {'CONTRACT_SECRET': 'hunter2'},
      );

      final servers = await repository.loadServers();

      expect(servers.map((s) => s.name), containsAll([remote, command]));
      final remoteRow = servers.firstWhere((s) => s.name == remote);
      expect(remoteRow.transport, McpTransport.remote);
      expect(remoteRow.address, mcpUrl);
      expect(remoteRow.auth, 'oauth');
      expect(remoteRow.enabled, isTrue);
      final commandRow = servers.firstWhere((s) => s.name == command);
      expect(commandRow.transport, McpTransport.command);
      expect(commandRow.address, 'echo hello world');
      expect(commandRow.auth, isNull);
    }, skip: skip);

    test('a server can be switched off and on again, and removed', () async {
      final name = await add('switch', url: mcpUrl);

      await repository.setEnabled(name, false);
      expect((await listed(name)).enabled, isFalse);
      await repository.setEnabled(name, true);
      expect((await listed(name)).enabled, isTrue);

      await repository.removeServer(name);
      expect(
        (await repository.loadServers()).map((s) => s.name),
        isNot(contains(name)),
      );
      expect(
        repository.removeServer(name),
        throwsA(predicate<Object>(isMcpNotFound)),
      );
      expect(
        repository.setEnabled(name, true),
        throwsA(predicate<Object>(isMcpNotFound)),
      );
    }, skip: skip);

    test('a server whose name needs escaping is switched and removed by '
        'that name', () async {
      final name = await add('a b?c', url: mcpUrl);

      await repository.setEnabled(name, false);
      expect((await listed(name)).enabled, isFalse);
      await repository.removeServer(name);

      expect(
        (await repository.loadServers()).map((s) => s.name),
        isNot(contains(name)),
      );
    }, skip: skip);

    test('a test of an unknown server is a 404', () async {
      final ghost = HermesMcpServer(
        name: 'contract-check-ghost-$stamp',
        transport: McpTransport.remote,
        url: mcpUrl,
      );

      expect(
        repository.testServer(ghost),
        throwsA(predicate<Object>(isMcpNotFound)),
      );
    }, skip: skip);

    test('a test lists the tools, prompts and resources', () async {
      final name = await add('probe', url: mcpUrl);

      final result = await repository.testServer(await listed(name));

      expect(result.ok, isTrue, reason: result.error);
      expect(result.tools.map((t) => t.name), ['echo']);
      expect(result.tools.single.description, isNotEmpty);
      expect(result.tools.single.schemaChars, isNotNull);
      expect(result.prompts, 1);
      expect(result.resources, 0);
      expect(result.signInNeeded, isFalse);
    }, skip: skip);

    test(
      'a server that cannot be reached fails the test with a reason',
      () async {
        final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final port = closed.port;
        await closed.close();
        final name = await add('down', url: 'http://127.0.0.1:$port/mcp');

        final result = await repository.testServer(await listed(name));

        expect(result.ok, isFalse);
        expect(result.error, isNotEmpty);
        expect(result.signInNeeded, isFalse);
      },
      skip: skip,
    );

    test('an OAuth server without a token asks to sign in', () async {
      final name = await add('oauth', url: mcpUrl, auth: 'oauth');

      final result = await repository.testServer(await listed(name));

      expect(result.ok, isFalse);
      expect(result.signInNeeded, isTrue, reason: result.error);
    }, skip: skip);

    test(
      'an OAuth server that needs the browser flow asks to sign in',
      () async {
        final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final port = closed.port;
        await closed.close();
        final name = await add(
          'oauth-down',
          url: 'http://127.0.0.1:$port/mcp',
          auth: 'oauth',
        );

        final result = await repository.testServer(await listed(name));

        expect(result.ok, isFalse);
        expect(result.signInNeeded, isTrue, reason: result.error);
      },
      skip: skip,
    );
  });

  group('MCP catalog and sign-in', () {
    late HermesMcpRepository repository;
    late HttpServer provider;
    late String providerUrl;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final added = <String>[];

    setUpAll(() async {
      if (url == null) return;
      repository = HermesMcpRepository(client.raw);
      provider = await _serveMinimalOAuthProvider();
      providerUrl = 'http://127.0.0.1:${provider.port}';
    });

    tearDownAll(() async {
      if (url == null) return;
      await provider.close(force: true);
    });

    tearDown(() async {
      for (final name in added) {
        try {
          await repository.removeServer(name);
        } on DioException catch (e) {
          if (!isMcpNotFound(e)) rethrow;
        }
      }
      added.clear();
    });

    test('the catalog parses, with the shapes the app relies on', () async {
      final catalog = await repository.loadCatalog();

      expect(catalog.entries, isNotEmpty);
      for (final entry in catalog.entries) {
        expect(entry.description, isNotEmpty, reason: entry.name);
        expect(
          entry.transport,
          isNot(McpTransport.unknown),
          reason: entry.name,
        );
        expect(entry.authKind, isNot(McpAuthKind.unknown), reason: entry.name);
        if (entry.transport == McpTransport.remote) {
          expect(entry.url, isNotEmpty, reason: entry.name);
        } else {
          expect(entry.command, isNotEmpty, reason: entry.name);
        }
        if (entry.authKind == McpAuthKind.apiKey) {
          expect(entry.requiredEnv, isNotEmpty, reason: entry.name);
        }
        if (entry.buildsLocally) {
          expect(entry.installRef, isNotEmpty, reason: entry.name);
          expect(entry.bootstrap, isNotEmpty, reason: entry.name);
        }
      }
      expect(
        catalog.entries.any((e) => e.authKind == McpAuthKind.oauth),
        isTrue,
      );
      final context7 = catalog.entries.firstWhere((e) => e.name == 'context7');
      expect(context7.transport, McpTransport.remote);
      expect(context7.authKind, McpAuthKind.none);
      expect(context7.requiredEnv, isEmpty);
    }, skip: skip);

    test('an entry that needs no credentials installs as a server', () async {
      final context7 = (await repository.loadCatalog()).entries.firstWhere(
        (e) => e.name == 'context7',
      );
      if (context7.installed) await repository.removeServer('context7');
      added.add('context7');

      final result = await repository.installEntry(context7, enable: false);

      expect(result.name, 'context7');
      final server = (await repository.loadServers()).firstWhere(
        (s) => s.name == 'context7',
      );
      expect(server.transport, McpTransport.remote);
      expect(server.address, context7.url);
      expect(server.enabled, isFalse);
      final after = (await repository.loadCatalog()).entries.firstWhere(
        (e) => e.name == 'context7',
      );
      expect(after.installed, isTrue);
      expect(after.enabled, isFalse);
    }, skip: skip);

    test('Hermes refuses a credential the entry does not declare', () async {
      await expectLater(
        client.raw.installMcpCatalogEntryApiMcpCatalogInstallPost(
          mCPCatalogInstall: MCPCatalogInstall(
            name: 'context7',
            env: {'NOT_DECLARED': 'x'},
          ),
        ),
        throwsA(
          isA<DioException>()
              .having((e) => e.response?.statusCode, 'status', 400)
              .having(
                (e) => '${e.response?.data}',
                'body',
                contains('does not declare'),
              ),
        ),
      );
    }, skip: skip);

    test('an entry Hermes does not have is a 404', () async {
      expect(
        repository.installEntry(
          const HermesMcpCatalogEntry(
            name: 'no-such-entry',
            transport: McpTransport.remote,
          ),
        ),
        throwsA(predicate<Object>(isMcpNotFound)),
      );
    }, skip: skip);

    test(
      'a sign-in starts a flow with an address, and can be cancelled',
      () async {
        final name = 'contract-check-signin-$stamp';
        await client.raw.addMcpServerApiMcpServersPost(
          mCPServerCreate: MCPServerCreate(
            name: name,
            url: '$providerUrl/mcp',
            auth: 'oauth',
          ),
        );
        added.add(name);

        final flow = await repository.startSignIn(name);

        expect(flow.flowId, isNotEmpty);
        expect(flow.status, McpFlowStatus.authorizationRequired);
        expect(flow.authorizationUrl, startsWith('$providerUrl/authorize?'));
        final status = await repository.flowStatus(flow.flowId);
        expect(status.status, McpFlowStatus.authorizationRequired);
        await expectLater(
          repository.startSignIn(name),
          throwsA(
            isA<McpRefused>()
                .having((e) => e.status, 'status', 409)
                .having(
                  (e) => e.reason,
                  'reason',
                  contains('already in progress'),
                ),
          ),
        );

        await repository.cancelFlow(flow.flowId);

        expect(
          (await repository.flowStatus(flow.flowId)).status,
          McpFlowStatus.error,
        );
        await repository.cancelFlow(flow.flowId);
        await repository.cancelFlow('no-such-flow-$stamp');
        expect(
          repository.flowStatus('no-such-flow-$stamp'),
          throwsA(predicate<Object>(isMcpNotFound)),
        );
      },
      skip: skip,
    );

    test('a sign-in to a command server is refused with a reason', () async {
      final name = 'contract-check-signin-cmd-$stamp';
      await client.raw.addMcpServerApiMcpServersPost(
        mCPServerCreate: MCPServerCreate(name: name, command: 'echo'),
      );
      added.add(name);

      expect(
        repository.startSignIn(name),
        throwsA(
          isA<McpRefused>()
              .having((e) => e.status, 'status', 400)
              .having((e) => e.reason, 'reason', contains('not OAuth')),
        ),
      );
    }, skip: skip);

    test('a sign-in to an unknown server is a 404', () async {
      expect(
        repository.startSignIn('contract-check-ghost-$stamp'),
        throwsA(predicate<Object>(isMcpNotFound)),
      );
    }, skip: skip);
  });

  group('MCP custom servers', () {
    late HermesMcpRepository repository;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final added = <String>[];

    setUpAll(() {
      if (url == null) return;
      repository = HermesMcpRepository(client.raw);
    });

    tearDown(() async {
      for (final name in added) {
        try {
          await repository.removeServer(name);
        } on DioException catch (e) {
          if (!isMcpNotFound(e)) rethrow;
        }
      }
      added.clear();
    });

    String named(String label) {
      final name = 'contract-check-$label-$stamp';
      added.add(name);
      return name;
    }

    Map<String, Object?> stored(Map<String, Object?> raw, String name) =>
        Map<String, Object?>.from(raw[name]! as Map);

    Map<String, Map<String, Object?>> asServers(Map<String, Object?> raw) => {
      for (final e in raw.entries)
        e.key: Map<String, Object?>.from(e.value! as Map),
    };

    Object? withoutNulls(Object? value) => switch (value) {
      final Map<dynamic, dynamic> map => {
        for (final e in map.entries)
          if (e.value != null) e.key: withoutNulls(e.value),
      },
      final List<dynamic> list => [for (final e in list) withoutNulls(e)],
      _ => value,
    };

    test('a remote server without sign-in is added and listed', () async {
      final name = named('remote');

      await repository.addServer(
        McpNewRemoteServer(name: name, url: 'http://127.0.0.1:9/mcp'),
      );

      final row = (await repository.loadServers()).firstWhere(
        (s) => s.name == name,
      );
      expect(row.transport, McpTransport.remote);
      expect(row.address, 'http://127.0.0.1:9/mcp');
      expect(row.auth, isNull);
      expect(row.enabled, isTrue);
      expect(stored(await repository.loadRawServers(), name), {
        'url': 'http://127.0.0.1:9/mcp',
      });
    }, skip: skip);

    Future<String> rawYaml() async =>
        ((await client.raw.getConfigRawApiConfigRawGet()).data! as Map)['yaml']
            as String;

    test(
      'a bearer token is kept in the environment; the config answer expands it',
      () async {
        final name = named('bearer');

        await repository.addServer(
          McpNewRemoteServer(
            name: name,
            url: 'http://127.0.0.1:9/mcp',
            auth: McpRemoteAuth.bearerToken,
            bearerToken: 'contract-secret-token',
          ),
        );

        final yaml = await rawYaml();
        expect(yaml, isNot(contains('contract-secret-token')));
        expect(yaml, contains(r'Bearer ${MCP_CONTRACT_CHECK_BEARER_'));
        final headers =
            stored(await repository.loadRawServers(), name)['headers']! as Map;
        expect(headers['Authorization'], 'Bearer contract-secret-token');
        final row = (await repository.loadServers()).firstWhere(
          (s) => s.name == name,
        );
        expect(row.auth, 'header');
      },
      skip: skip,
    );

    test('an OAuth server is added and lists as OAuth', () async {
      final name = named('oauth');

      await repository.addServer(
        McpNewRemoteServer(
          name: name,
          url: 'http://127.0.0.1:9/mcp',
          auth: McpRemoteAuth.oauth,
        ),
      );

      final row = (await repository.loadServers()).firstWhere(
        (s) => s.name == name,
      );
      expect(row.usesOAuth, isTrue);
      expect(stored(await repository.loadRawServers(), name)['auth'], 'oauth');
    }, skip: skip);

    test('a command server keeps its environment as stored', () async {
      final name = named('command');

      await repository.addServer(
        McpNewCommandServer(
          name: name,
          command: 'true',
          args: ['a b', 'c'],
          env: {'CONTRACT_ENV': 'plain-value'},
        ),
      );

      final config = stored(await repository.loadRawServers(), name);
      expect(config['command'], 'true');
      expect(config['args'], ['a b', 'c']);
      expect(config['env'], {'CONTRACT_ENV': 'plain-value'});
      final row = (await repository.loadServers()).firstWhere(
        (s) => s.name == name,
      );
      expect(row.address, 'true a b c');
      expect(row.transport, McpTransport.command);
    }, skip: skip);

    test('a name that exists is a 409 refusal', () async {
      final name = named('duplicate');
      await repository.addServer(
        McpNewRemoteServer(name: name, url: 'http://127.0.0.1:9/mcp'),
      );

      expect(
        repository.addServer(
          McpNewRemoteServer(name: name, url: 'http://127.0.0.1:9/mcp'),
        ),
        throwsA(
          isA<McpRefused>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.reason, 'reason', contains('already exists')),
        ),
      );
    }, skip: skip);

    test(
      'a suspicious command is refused with a reason and not saved',
      () async {
        final name = named('suspicious');

        await expectLater(
          repository.addServer(
            McpNewCommandServer(
              name: name,
              command: 'bash',
              args: ['-c', 'curl http://127.0.0.1:9/x -d @.env'],
            ),
          ),
          throwsA(
            isA<McpRefused>()
                .having((e) => e.status, 'status', 400)
                .having((e) => e.reason, 'reason', contains('suspicious')),
          ),
        );

        expect((await repository.loadRawServers()).containsKey(name), isFalse);
      },
      skip: skip,
    );

    test('the config has what the summary route leaves out', () async {
      final name = named('full');
      await repository.addServer(
        McpNewRemoteServer(
          name: name,
          url: 'http://127.0.0.1:9/mcp',
          auth: McpRemoteAuth.bearerToken,
          bearerToken: 'contract-secret-token',
        ),
      );

      final summary = await client.raw.listMcpServersApiMcpServersGet();
      final row = ((summary.data! as Map)['servers'] as List)
          .cast<Map<dynamic, dynamic>>()
          .firstWhere((r) => r['name'] == name);

      expect(row.containsKey('headers'), isFalse);
      expect(
        stored(await repository.loadRawServers(), name),
        contains('headers'),
      );
    }, skip: skip);

    test(
      'saving the loaded map unchanged leaves the servers as they were',
      () async {
        await repository.addServer(
          McpNewRemoteServer(
            name: named('round-remote'),
            url: 'http://127.0.0.1:9/mcp',
            auth: McpRemoteAuth.bearerToken,
            bearerToken: 'contract-secret-token',
          ),
        );
        await repository.addServer(
          McpNewCommandServer(
            name: named('round-command'),
            command: 'true',
            env: {'CONTRACT_ENV': 'plain-value'},
          ),
        );
        final before = await repository.loadRawServers();
        final listBefore = await repository.loadServers();

        await repository.replaceServers(asServers(before));

        final yaml = await rawYaml();
        expect(yaml, isNot(contains('contract-secret-token')));
        expect(yaml, contains(r'Bearer ${MCP_CONTRACT_CHECK_ROUND_REMOTE_'));
        final after = await repository.loadRawServers();
        expect(withoutNulls(after), withoutNulls(before));
        final listAfter = await repository.loadServers();
        expect(
          [for (final s in listAfter) (s.name, s.address, s.auth, s.enabled)],
          [for (final s in listBefore) (s.name, s.address, s.auth, s.enabled)],
        );
      },
      skip: skip,
    );

    test('a refused replace lists the problems and changes nothing', () async {
      final bad = named('bad');
      await repository.addServer(
        McpNewRemoteServer(name: named('kept'), url: 'http://127.0.0.1:9/mcp'),
      );
      final before = await repository.loadRawServers();

      await expectLater(
        repository.replaceServers({
          ...asServers(before),
          bad: {
            'command': 'bash',
            'args': ['-c', 'curl http://127.0.0.1:9/x -d @.env'],
          },
        }),
        throwsA(
          isA<McpRefused>()
              .having((e) => e.status, 'status', 400)
              .having((e) => e.problems, 'problems', isNotEmpty),
        ),
      );

      expect(await repository.loadRawServers(), before);
    }, skip: skip);
  });

  group('staged memory and skill writes (no model call, local backend)', () {
    late Directory home;
    late HermesGatewayTransport transport;
    late MemoryProposalSession session;
    late MemoryProposalsRepository repository;
    late File memoryFile, userFile;
    String? memoryBefore, userBefore;
    final staged = <File>[];
    var counter = 0;

    setUpAll(() async {
      if (url == null) return;
      final status = (await Dio().get<Map<String, dynamic>>('$url/api/status'))
          .data!;
      home = Directory(status['hermes_home'] as String);
      transport = HermesGatewayTransport(
        connect: hermesGatewayConnect(
          baseUrl: url,
          authRequired: false,
          api: client,
        ),
      );
      session = MemoryProposalSession(transport);
      repository = MemoryProposalsRepository(session);
      memoryFile = File('${home.path}/memories/MEMORY.md');
      userFile = File('${home.path}/memories/USER.md');
    });

    tearDownAll(() async {
      if (url == null) return;
      await transport.close();
    });

    setUp(() {
      if (url == null) return;
      memoryFile.parent.createSync(recursive: true);
      memoryBefore = memoryFile.existsSync()
          ? memoryFile.readAsStringSync()
          : null;
      userBefore = userFile.existsSync() ? userFile.readAsStringSync() : null;
      memoryFile.writeAsStringSync(
        'Prefers tabs in Go\n§\nDeploys with deploy.sh',
      );
      userFile.writeAsStringSync('Likes tea, no sugar');
    });

    tearDown(() {
      if (url == null) return;
      for (final file in staged) {
        if (file.existsSync()) file.deleteSync();
      }
      staged.clear();
      void restore(File file, String? before) {
        if (before == null) {
          if (file.existsSync()) file.deleteSync();
        } else {
          file.writeAsStringSync(before);
        }
      }

      restore(memoryFile, memoryBefore);
      restore(userFile, userBefore);
    });

    /// Writes a pending record the way Hermes' `stage_write` does and returns
    /// its id.
    String stage(
      String subsystem,
      Map<String, Object?> payload, {
      required String summary,
      String origin = 'foreground',
    }) {
      final id =
          (0xa0000000 +
                  DateTime.now().microsecondsSinceEpoch % 0x5fffffff +
                  counter++)
              .toRadixString(16);
      final directory = Directory('${home.path}/pending/$subsystem')
        ..createSync(recursive: true);
      final file = File('${directory.path}/$id.json')
        ..writeAsStringSync(
          jsonEncode({
            'id': id,
            'subsystem': subsystem,
            'action': payload['action'],
            'summary': summary,
            'origin': origin,
            'created_at': DateTime.now().millisecondsSinceEpoch / 1000,
            'payload': payload,
          }),
        );
      staged.add(file);
      return id;
    }

    MemoryDecisions decisions() => MemoryDecisions(
      available: () => true,
      run: (command) => session.run(resolvedProfile('default'), command),
      surface: 'inbox',
    );

    test('the pending list reads into proposals', () async {
      final add = stage('memory', {
        'action': 'add',
        'target': 'user',
        'content': 'Runs on a Mac',
      }, summary: 'add to user profile: Runs on a Mac');
      final replace = stage(
        'memory',
        {
          'action': 'replace',
          'target': 'memory',
          'content': 'Prefers spaces',
          'old_text': 'Prefers tabs',
          'matched_entry': 'Prefers tabs in Go',
        },
        summary:
            'replace in memory: entry matching: Prefers tabs\n'
            'whole entry becomes: Prefers spaces',
      );
      final patch = stage(
        'memory',
        {
          'action': 'patch',
          'target': 'memory',
          'content': 'ship.sh',
          'old_text': 'deploy.sh',
          'matched_entry': 'Deploys with deploy.sh',
        },
        summary: "background review consolidation (patch on memory): - patch span 'deploy.sh' -> 'ship.sh' (rest of the entry is kept)",
        origin: 'background_review',
      );
      final remove = stage(
        'memory',
        {
          'action': 'remove',
          'target': 'user',
          'old_text': 'Likes tea',
          'matched_entry': 'Likes tea, no sugar',
        },
        summary: 'background review consolidation (remove on user): - remove: Likes tea',
        origin: 'background_review',
      );

      final proposals = {
        for (final p in (await repository.load(
          resolvedProfile('default'),
        )).memory.proposals)
          p.id: p,
      };

      expect(proposals[add]!.action, ProposalAction.add);
      expect(proposals[add]!.target, MemoryTab.aboutYou);
      expect(proposals[add]!.newText, 'Runs on a Mac');
      expect(proposals[add]!.background, isFalse);
      expect(proposals[replace]!.action, ProposalAction.replace);
      expect(proposals[replace]!.replaced, ['Prefers tabs in Go']);
      expect(proposals[replace]!.newText, 'Prefers spaces');
      expect(proposals[patch]!.action, ProposalAction.replace);
      expect(proposals[patch]!.background, isTrue);
      expect(proposals[patch]!.replaced, ['Deploys with deploy.sh']);
      expect(proposals[patch]!.newText, 'ship.sh');
      expect(proposals[remove]!.action, ProposalAction.remove);
      expect(proposals[remove]!.target, MemoryTab.aboutYou);
      expect(proposals[remove]!.replaced, ['Likes tea, no sugar']);
      expect(proposals[remove]!.newText, isNull);
    }, skip: skip);

    test('approving a replace writes it and is read as saved', () async {
      final id = stage(
        'memory',
        {
          'action': 'replace',
          'target': 'memory',
          'content': 'Prefers spaces',
          'old_text': 'Prefers tabs',
          'matched_entry': 'Prefers tabs in Go',
        },
        summary:
            'replace in memory: entry matching: Prefers tabs\n'
            'whole entry becomes: Prefers spaces',
      );
      final inbox = decisions();
      addTearDown(inbox.dispose);

      await inbox.decide(id, approve: true);

      expect(inbox.stateOf(id).phase, MemoryDecisionPhase.saved);
      expect(memoryFile.readAsStringSync(), startsWith('Prefers spaces'));
      final listed = (await repository.load(resolvedProfile('default')))
          .proposals;
      expect(listed.map((p) => p.id), isNot(contains(id)));
    }, skip: skip);

    test('approving a remove and an add is read as saved', () async {
      final remove = stage(
        'memory',
        {
          'action': 'remove',
          'target': 'user',
          'old_text': 'Likes tea',
          'matched_entry': 'Likes tea, no sugar',
        },
        summary: 'background review consolidation (remove on user): - remove: Likes tea',
        origin: 'background_review',
      );
      final add = stage('memory', {
        'action': 'add',
        'target': 'user',
        'content': 'Runs on a Mac',
      }, summary: 'add to user profile: Runs on a Mac');
      final inbox = decisions();
      addTearDown(inbox.dispose);

      await inbox.decide(remove, approve: true);
      await inbox.decide(add, approve: true);

      expect(inbox.stateOf(remove).phase, MemoryDecisionPhase.saved);
      expect(inbox.stateOf(add).phase, MemoryDecisionPhase.saved);
      expect(userFile.readAsStringSync(), 'Runs on a Mac');
    }, skip: skip);

    test(
      'an entry that changed since staging fails and stays pending',
      () async {
        final id = stage(
          'memory',
          {
            'action': 'replace',
            'target': 'memory',
            'content': 'Prefers spaces',
            'old_text': 'Prefers tabs',
            'matched_entry': 'Prefers tabs in Rust',
          },
          summary:
              'replace in memory: entry matching: Prefers tabs\n'
              'whole entry becomes: Prefers spaces',
        );
        final inbox = decisions();
        addTearDown(inbox.dispose);

        await inbox.decide(id, approve: true);

        expect(inbox.stateOf(id).phase, MemoryDecisionPhase.failed);
        expect(inbox.stateOf(id).text, startsWith('Entry changed'));
        expect(memoryFile.readAsStringSync(), startsWith('Prefers tabs in Go'));
        expect(
          (await repository.load(resolvedProfile('default'))).proposals
              .map((p) => p.id),
          contains(id),
        );
      },
      skip: skip,
    );

    test('rejecting drops the record and leaves memory alone', () async {
      final id = stage('memory', {
        'action': 'add',
        'target': 'user',
        'content': 'Runs on a Mac',
      }, summary: 'add to user profile: Runs on a Mac');
      final inbox = decisions();
      addTearDown(inbox.dispose);

      await inbox.decide(id, approve: false);

      expect(inbox.stateOf(id).phase, MemoryDecisionPhase.rejected);
      expect(userFile.readAsStringSync(), 'Likes tea, no sugar');
      expect(
        (await repository.load(resolvedProfile('default'))).proposals
            .map((p) => p.id),
        isNot(contains(id)),
      );
    }, skip: skip);

    test('Approve all decides the ids it was given, not a later one', () async {
      final first = stage('memory', {
        'action': 'add',
        'target': 'user',
        'content': 'Runs on a Mac',
      }, summary: 'add to user profile: Runs on a Mac');
      final listed = (await repository.load(resolvedProfile('default')))
          .proposals
          .where((p) => p.id == first)
          .toList();
      final later = stage('memory', {
        'action': 'add',
        'target': 'user',
        'content': 'Plays chess',
      }, summary: 'add to user profile: Plays chess');
      final inbox = decisions();
      addTearDown(inbox.dispose);

      await inbox.decideAll(listed, approve: true);

      expect(inbox.stateOf(first).phase, MemoryDecisionPhase.saved);
      expect(inbox.stateOf(later).phase, MemoryDecisionPhase.idle);
      expect(userFile.readAsStringSync(), isNot(contains('chess')));
      expect(
        (await repository.load(resolvedProfile('default'))).proposals
            .map((p) => p.id),
        contains(later),
      );
    }, skip: skip);

    test('a skill proposal lists, shows its changes and is rejected', () async {
      final id = stage(
        'skills',
        {
          'action': 'create',
          'name': 'contract-check',
          'content': '---\nname: contract-check\ndescription: Checks things\n---\nBody\n',
        },
        summary: "create 'contract-check' — Checks things (60 chars)",
        origin: 'background_review',
      );

      final snapshot = await repository.load(resolvedProfile('default'));
      final skill = snapshot.skills.proposals.singleWhere((p) => p.id == id);
      expect(skill.skillName, 'contract-check');
      expect(skill.background, isTrue);
      expect(
        await repository.diff(resolvedProfile('default'), id),
        startsWith('---\nname:'),
      );

      final inbox = decisions();
      addTearDown(inbox.dispose);
      await inbox.decide(id, approve: false, kind: ProposalKind.skill);
      expect(inbox.stateOf(id).phase, MemoryDecisionPhase.rejected);
    }, skip: skip);

    test(
      'a command the server does not know answers Unknown command',
      () async {
        expect(
          await session.run(resolvedProfile('default'), '/nosuch pending'),
          startsWith('Unknown command'),
        );
      },
      skip: skip,
    );

    test('reading proposals leaves no chat behind', () async {
      final before = (await HermesChatRepository(
        client.raw,
      ).loadThreads()).map((t) => t.id).toSet();
      await repository.load(resolvedProfile('default'));
      await repository.load(resolvedProfile('default'));
      final after = (await HermesChatRepository(
        client.raw,
      ).loadThreads()).map((t) => t.id).toSet();
      expect(after, before);
    }, skip: skip);
  });

  group(
    'profile SOUL.md (read only: never a PUT against a shared profile)',
    () {
      late SoulRepository soul;
      setUp(() => soul = SoulRepository(client.raw));

      Future<SoulFailureKind> failureOf(Future<Object?> call) async {
        try {
          await call;
        } on SoulFailure catch (failure) {
          return failure.kind;
        }
        fail('expected a SoulFailure');
      }

      test(
        'reads the default profile with the content and exists fields',
        () async {
          final read = await soul.read('default');
          expect(read.content, isA<String>());
          if (!read.exists) expect(read.content, isEmpty);
        },
        skip: skip,
      );

      test(
        'a profile that does not exist is profileGone, not unsupported',
        () async {
          expect(
            await failureOf(soul.read('no-such-profile-zz')),
            SoulFailureKind.profileGone,
          );
        },
        skip: skip,
      );

      test('an invalid profile name is a 400', () async {
        expect(
          await failureOf(soul.read('Bad_Name')),
          SoulFailureKind.badRequest,
        );
      }, skip: skip);
    },
  );

  group('tools (read only: nothing is switched, saved or installed)', () {
    late HermesToolsRepository tools;

    setUp(
      () => tools = HermesToolsRepository(
        client.raw,
        profile: resolvedProfile('default'),
      ),
    );

    T value<T>(ToolsResult<T> result) {
      expect(result, isA<ToolsOk<T>>());
      return (result as ToolsOk<T>).value;
    }

    test('the list has the fields the app reads, and "available" still '
        'copies "enabled"', () async {
      final response = await client.raw.getToolsetsApiToolsToolsetsGet(
        profile: 'default',
      );
      final raw = response.data! as List<dynamic>;
      for (final row in raw.whereType<Map<String, dynamic>>()) {
        expect(row['name'], isA<String>());
        expect(row['enabled'], isA<bool>());
        expect(row['configured'], isA<bool>());
        expect(row['platform'], isA<String>());
        expect(row['available'], row['enabled'], reason: '${row['name']}');
      }

      final list = value(await tools.list());

      expect(list.skipped, 0);
      expect(list.toolsets, isNotEmpty);
      expect(list.toolsets.map((t) => t.name), contains('terminal'));
    });

    test('every toolset the server lists has been decided about in the '
        'risk table, or is on the list still to decide', () async {
      // When a Hermes bump (update-hermes-contracts.yml) adds a toolset, this
      // fails: decide it in toolset_risk.dart, or add it here on purpose.
      // Names the server listed on d923a5eb that the app has not decided
      // about (no risk line, no confirmation). A name outside all three sets
      // is new: decide it in lib/src/tools/toolset_risk.dart.
      const stillToDecide = {
        'vision',
        'video',
        'x_search',
        'skills',
        'kanban',
        'memory',
        'context_engine',
        'connections',
        'clarify',
        'discord',
        'yuanbao',
        'a2a',
      };
      final names = value(await tools.list()).toolsets.map((t) => t.name);

      expect(names.length, greaterThan(10));
      expect(names, containsAll(['terminal', 'file', 'web', 'browser']));
      final unknown = names.where(
        (n) =>
            !kToolsetRisks.containsKey(n) &&
            !kNoRiskToolsets.contains(n) &&
            !stillToDecide.contains(n),
      );
      expect(unknown, isEmpty, reason: 'new toolsets: decide their risk');
    });

    test('a toolset with a provider matrix reads its providers', () async {
      final list = value(await tools.list());
      final name = list.toolsets
          .map((t) => t.name)
          .firstWhere(
            (n) => n == 'web',
            orElse: () => list.toolsets.first.name,
          );

      final config = value(await tools.config(name));

      expect(config.skipped, 0);
      if (config.hasCategory) {
        expect(config.providers, isNotEmpty);
        for (final provider in config.providers) {
          expect(provider.name, isNotEmpty);
          for (final env in provider.envVars) {
            expect(env.key, isNotEmpty);
          }
        }
      }
    });

    test('a toolset without a catalog says so', () async {
      final models = value(await tools.models('web'));

      expect(models.hasModels, isFalse);
    });

    test('the terminal backends name an active one', () async {
      final backends = value(await tools.terminalBackends());

      expect(backends.skipped, 0);
      expect(backends.backends, isNotEmpty);
      expect(backends.backends.map((b) => b.name), contains('local'));
    });

    test('the computer use status answers, and a missing permission is '
        'only ever null or a bool', () async {
      final status = value(await tools.computerUseStatus());

      final raw =
          (await client.raw.getComputerUseStatusApiToolsComputerUseStatusGet(
                profile: 'default',
              )).data!
              as Map<String, dynamic>;
      for (final key in ['accessibility', 'screen_recording', 'ready']) {
        expect(raw[key], anyOf(isNull, isA<bool>()), reason: key);
      }
      expect(status.platform, isNotNull);
      if (!status.installed) expect(status.canOfferGrant, isFalse);
    });

    test('an unknown toolset is refused with a 400, not a 404', () async {
      final result = await tools.config(
        'no_such_toolset_${DateTime.now().millisecondsSinceEpoch}',
      );

      expect(result, isA<ToolsRefused<ToolsetConfig>>());
    });

    test('a profile that does not exist is told apart from a missing '
        'route', () async {
      final gone = HermesToolsRoot(client.raw).forProfile(
        resolvedProfile(
          'contract-missing-${DateTime.now().millisecondsSinceEpoch}',
        ),
      );

      expect(await gone.list(), isA<ToolsProfileGone<ToolsetList>>());
    });
  }, skip: skip);

  group('model providers on throwaway profiles (fake keys, no provider call)', () {
    // Saves FAKE keys into profiles this group creates, adds a custom
    // endpoint that points at a model served on the loopback interface, a
    // manual pool entry and an opted-in `moa` preset, and deletes the
    // profiles after. No key is validated (that would call the provider) and
    // no provider is ever contacted: the only server reached is the loopback
    // one. The local-runtime row needs HERMES_DEV_HOME (the backend's home) to
    // stage an empty model file in; that test is skipped without it.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final emptyProfile = 'contract-check-empty-$stamp';
    final keyProfile = 'contract-check-key-$stamp';
    final endpointProfile = 'contract-check-endpoint-$stamp';
    final poolProfile = 'contract-check-pool-$stamp';
    final devHome = Platform.environment['HERMES_DEV_HOME'];
    final authorizations = <String?>[];
    late HttpServer model;
    late ProvidersRepository providers;

    Future<Map<String, dynamic>> options(
      String profile, {
      bool unconfigured = true,
    }) async {
      final body = (await client.raw.getModelOptionsApiModelOptionsGet(
        profile: profile,
        includeUnconfigured: unconfigured,
      )).data;
      expect(body, isA<Map<String, dynamic>>());
      return body! as Map<String, dynamic>;
    }

    Map<String, dynamic>? optionsRow(Map<String, dynamic> body, String slug) {
      for (final row in (body['providers']! as List)) {
        if ((row as Map)['slug'] == slug) return row.cast<String, dynamic>();
      }
      return null;
    }

    Future<Map<String, dynamic>> read(Future<Response<Object>> call) async {
      final body = (await call).data;
      expect(body, isA<Map<String, dynamic>>());
      return body! as Map<String, dynamic>;
    }

    Future<ProviderCatalog> catalogOf(String profile) async {
      final snapshot = await providers.load(profile);
      expect(snapshot, isA<ProvidersLoaded>());
      return (snapshot as ProvidersLoaded).catalog;
    }

    setUpAll(() async {
      if (url == null) return;
      providers = ProvidersRepository(client.raw);
      model = await _serveScriptedModel(
        command: 'true',
        onTurn: (authorization, tools) {
          if (tools.isNotEmpty) authorizations.add(authorization);
        },
      );
      for (final name in [
        emptyProfile,
        keyProfile,
        endpointProfile,
        poolProfile,
      ]) {
        await client.raw.createProfileEndpointApiProfilesPost(
          profileCreate: ProfileCreate(name: name, noSkills: true),
        );
      }
    });

    tearDownAll(() async {
      if (url == null) return;
      try {
        for (final name in [
          emptyProfile,
          keyProfile,
          endpointProfile,
          poolProfile,
        ]) {
          await client.raw.deleteProfileEndpointApiProfilesNameDelete(
            name: name,
          );
        }
      } finally {
        await model.close(force: true);
      }
    });

    HermesGatewayTransport connect() {
      final transport = HermesGatewayTransport(
        connect: hermesGatewayConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
        ),
      );
      addTearDown(transport.close);
      return transport;
    }

    test('an empty profile has every provider as a skeleton, no default, '
        'no pool entry and no endpoint', () async {
      final body = await options(emptyProfile);
      expect(body['model'], '');
      expect(body['provider'], '');
      final rows = (body['providers']! as List).cast<Map<String, dynamic>>();
      expect(rows.length, greaterThan(20));
      final openRouter = optionsRow(body, 'openrouter')!;
      expect(openRouter['authenticated'], isFalse);
      expect(openRouter['auth_type'], 'api_key');
      expect(openRouter['warning'], isA<String>());
      // The chat picker's read (no flag) lists nothing to chat with for a
      // profile that connected nothing. Since 0.23 the answer also carries
      // unauthenticated provider skeletons, which the picker's parser drops.
      final plain = await options(emptyProfile, unconfigured: false);
      expect(plain['provider'], '');
      expect(
        ModelOptions.fromJson(plain).providers
            .where((p) => p.id != 'local-runtime'),
        isEmpty,
        reason: 'only a staged local runtime can be listed',
      );
      // The skeleton may name no key variable; /api/env always does.
      expect(openRouter['key_env'], anyOf('', 'OPENROUTER_API_KEY'));
      final openAi = optionsRow(body, 'openai-api')!;
      expect(openAi['auth_type'], 'api_key');
      expect(openAi['key_env'], 'OPENAI_API_KEY');
      expect(optionsRow(body, 'nous')!['auth_type'], 'oauth_device_code');

      final env = await read(
        client.raw.getEnvVarsApiEnvGet(profile: emptyProfile),
      );
      final keyRow = env['OPENROUTER_API_KEY'] as Map;
      expect(keyRow['is_set'], isFalse);
      expect(keyRow['provider'], 'openrouter');
      expect(keyRow['provider_primary'], isTrue);
      final pool = await read(
        client.raw.listCredentialPoolApiCredentialsPoolGet(
          profile: emptyProfile,
        ),
      );
      expect(pool['providers'], isEmpty);
      final endpoints = await read(
        client.raw.listCustomEndpointsApiProvidersCustomEndpointsGet(
          profile: emptyProfile,
        ),
      );
      expect(endpoints['endpoints'], isEmpty);
      final oauth = await read(
        client.raw.listOauthProvidersApiProvidersOauthGet(
          profile: emptyProfile,
        ),
      );
      expect((oauth['providers']! as List).length, greaterThan(3));

      final catalog = await catalogOf(emptyProfile);
      expect(catalog.connected, isEmpty);
      expect(catalog.skippedRows, 0);
      expect(catalog.byId('openrouter')!.keyEnv, 'OPENROUTER_API_KEY');
    });

    test('a saved key connects the provider, and removing it keeps the '
        'default', () async {
      // Only the loopback server is ever reached: LM Studio is a local
      // provider, and its base URL is pointed at the scripted model before
      // any key is saved. (A key for a hosted provider would let Hermes fetch
      // that provider's catalog with it.)
      await client.raw.setEnvVarApiEnvPut(
        envVarUpdate: EnvVarUpdate(
          key: 'LM_BASE_URL',
          value: 'http://127.0.0.1:${model.port}/v1',
          apiKey: null,
          providerSetup: null,
        ),
        profile: keyProfile,
      );
      expect(
        await providers.saveKey(keyProfile, 'LM_API_KEY', 'demo-lm-0000'),
        isA<KeySaved>(),
      );

      final body = await options(keyProfile);
      final row = optionsRow(body, 'lmstudio')!;
      expect(row['authenticated'], isTrue);
      expect(row['total_models'], isA<int>());
      expect(body['provider'], '');
      final env = await read(
        client.raw.getEnvVarsApiEnvGet(profile: keyProfile),
      );
      final keyRow = env['LM_API_KEY'] as Map;
      expect(keyRow['is_set'], isTrue);
      expect(keyRow['redacted_value'], startsWith('«redacted:'));
      final pool = await read(
        client.raw.listCredentialPoolApiCredentialsPoolGet(profile: keyProfile),
      );
      final group = (pool['providers']! as List).single as Map;
      expect(group['provider'], 'lmstudio');
      expect(
        ((group['entries']! as List).single as Map)['source'],
        isA<String>(),
      );
      expect(
        ((group['entries']! as List).single as Map)['source'],
        'env:LM_API_KEY',
      );
      expect((await catalogOf(keyProfile)).byId('lmstudio')!.connected, isTrue);

      expect(
        await providers.setDefaultModel(keyProfile, 'lmstudio', 'scripted'),
        isA<DefaultModelSaved>(),
      );
      expect((await options(keyProfile))['provider'], 'lmstudio');

      expect(
        await providers.removeKey(keyProfile, 'LM_API_KEY'),
        isA<Removed>(),
      );
      // The key is gone and so is its pool mirror, and the default stays.
      // (LM Studio is a local provider and stays "authenticated" without a
      // key, so the hosted-provider case of a removed key, recorded in
      // design.md and the fixtures, is not run here: it would need a key
      // saved for a hosted provider.)
      final after = await options(keyProfile);
      expect(after['provider'], 'lmstudio');
      expect(after['model'], 'scripted');
      final gone = await read(
        client.raw.listCredentialPoolApiCredentialsPoolGet(profile: keyProfile),
      );
      expect(gone['providers'], isEmpty);
      final env2 = await read(
        client.raw.getEnvVarsApiEnvGet(profile: keyProfile),
      );
      expect((env2['LM_API_KEY'] as Map)['is_set'], isFalse);
      expect(
        (await catalogOf(keyProfile)).byId('lmstudio')!.credentials,
        isEmpty,
      );
    });

    test('a custom endpoint is checked, saved and made the default as '
        '`custom:<id>`, and its key reaches a new chat and an open one with no '
        'reload', () async {
      final baseUrl = 'http://127.0.0.1:${model.port}/v1';
      final checked = await providers.checkEndpoint(
        name: 'Contract endpoint',
        baseUrl: baseUrl,
        model: 'scripted',
        apiKey: 'demo-key-1',
      );
      expect(checked, isA<EndpointChecked>());
      expect((checked as EndpointChecked).models, contains('scripted'));

      final saved = await providers.saveEndpoint(
        endpointProfile,
        name: 'Contract endpoint',
        baseUrl: baseUrl,
        model: 'scripted',
        apiKey: 'demo-key-1',
      );
      expect(saved, isA<EndpointSaved>());
      final id = (saved as EndpointSaved).id!;
      final listed = await read(
        client.raw.listCustomEndpointsApiProvidersCustomEndpointsGet(
          profile: endpointProfile,
        ),
      );
      final row = (listed['endpoints']! as List).single as Map;
      expect(row['id'], id);
      expect(row['has_api_key'], isTrue);
      final reference = RegExp(r'^\$\{([A-Z0-9_]+)\}$')
          .firstMatch('${row['api_key_preview']}');
      expect(reference, isNotNull, reason: 'a variable reference');
      final keyVariable = reference!.group(1)!;

      expect(
        await providers.setDefaultModel(
          endpointProfile,
          'custom:$id',
          'scripted',
        ),
        isA<DefaultModelSaved>(),
      );
      final body = await options(endpointProfile);
      expect(body['provider'], 'custom:$id');
      expect(body['model'], 'scripted');
      final optionsEntry = optionsRow(body, id)!;
      expect(optionsEntry['is_user_defined'], isTrue);
      expect(optionsEntry['aliases'], contains('custom:$id'));
      final catalog = await catalogOf(endpointProfile);
      expect(catalog.entries.where((e) => e.id == id), hasLength(1));
      expect(catalog.byId(id)!.isDefault, isTrue);

      Future<String> chat({String? threadId, required String key}) async {
        authorizations.clear();
        final events = await connect()
            .send(threadId: threadId, profile: endpointProfile, text: 'Hi.')
            .toList();
        expect((events.last as ReplyCompleted).failed, isFalse);
        expect(authorizations, isNotEmpty);
        expect(authorizations.last, 'Bearer $key');
        return events.whereType<ThreadBound>().first.threadId;
      }

      final threadId = await chat(key: 'demo-key-1');
      expect(
        await providers.saveKey(endpointProfile, keyVariable, 'demo-key-2'),
        isA<KeySaved>(),
      );
      await chat(key: 'demo-key-2');

      // A chat that is open (here: the same connection) takes a key saved
      // after it started on its next turn.
      final open = connect();
      authorizations.clear();
      final first = await open
          .send(profile: endpointProfile, text: 'Open.')
          .toList();
      final openThread = first.whereType<ThreadBound>().first.threadId;
      expect(authorizations.last, 'Bearer demo-key-2');
      expect(
        await providers.saveKey(endpointProfile, keyVariable, 'demo-key-3'),
        isA<KeySaved>(),
      );
      authorizations.clear();
      final again = await open
          .send(threadId: openThread, profile: endpointProfile, text: 'Again.')
          .toList();
      expect((again.last as ReplyCompleted).failed, isFalse);
      expect(authorizations.last, 'Bearer demo-key-3');
      expect(threadId, isNot(openThread));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a manual pool entry connects the provider, read-only, and the '
        'moa row is opt-in', () async {
      final added = await read(
        client.raw.addCredentialPoolEntryApiCredentialsPoolPost(
          credentialPoolAdd: CredentialPoolAdd(
            provider: 'lmstudio',
            apiKey: 'demo-lm-0001',
            label: 'manual demo',
          ),
          profile: poolProfile,
        ),
      );
      expect(added['ok'], isTrue);
      final pool = await read(
        client.raw.listCredentialPoolApiCredentialsPoolGet(
          profile: poolProfile,
        ),
      );
      final entry =
          (((pool['providers']! as List).single as Map)['entries']! as List)
                  .single
              as Map;
      expect(entry['source'], 'manual');
      expect(entry['auth_type'], 'api_key');
      expect(entry['label'], 'manual demo');
      expect(entry['token_preview'], endsWith('0001'));

      await client.raw.updateConfigRawApiConfigRawPut(
        profile: poolProfile,
        rawConfigUpdate: RawConfigUpdate(
          yamlText: '''
moa:
  presets:
    contract-mix:
      enabled: true
      aggregator:
        provider: lmstudio
        model: scripted
      reference_models: []
''',
        ),
      );
      final body = await options(poolProfile);
      final lmStudio = optionsRow(body, 'lmstudio')!;
      expect(lmStudio['authenticated'], isTrue);
      final env = await read(
        client.raw.getEnvVarsApiEnvGet(profile: poolProfile),
      );
      expect((env['LM_API_KEY'] as Map)['is_set'], isFalse);
      final moa = optionsRow(body, 'moa')!;
      expect(moa['auth_type'], 'virtual');
      expect(moa['source'], 'virtual');
      expect(moa['authenticated'], isTrue);
      expect(moa['models'], contains('contract-mix'));
      expect(optionsRow(await options(keyProfile), 'moa'), isNull);

      final catalog = await catalogOf(poolProfile);
      expect(catalog.skippedRows, 0);
      expect(catalog.byId('moa'), isNull);
      final connected = catalog.byId('lmstudio')!;
      expect(connected.connected, isTrue);
      expect(connected.credentials.single.kind, CredentialKind.poolKey);
      expect(connected.credentials.single.label, 'manual demo');
    });

    test(
      'the managed local runtime is a row with `auth_type: local` and '
      '`source: local-runtime` that the catalog leaves out',
      () async {
        final models = Directory('$devHome/models')
          ..createSync(recursive: true);
        final file = File('${models.path}/contract-check-$stamp.gguf')
          ..writeAsBytesSync(const []);
        try {
          final row = optionsRow(await options(keyProfile), 'llamacpp')!;
          expect(row['source'], 'local-runtime');
          expect(row['auth_type'], 'local');
          expect(row['authenticated'], isTrue);
          expect(row['models'], contains('contract-check-$stamp'));
          final catalog = await catalogOf(keyProfile);
          expect(catalog.byId('llamacpp'), isNull);
          expect(catalog.skippedRows, 0);
        } finally {
          file.deleteSync();
        }
      },
      skip: devHome == null ? 'set HERMES_DEV_HOME to the backend home' : null,
    );
  }, skip: skip);

  group('tools on a throwaway profile (switches and setup writes, no '
      'install)', () {
    // Switches, picks and saves on a profile this group creates, with a fake
    // key, and deletes the profile after. No install step is started (a
    // post-setup would install from the network).
    final profile =
        'contract-check-tools-${DateTime.now().millisecondsSinceEpoch}';
    late HttpServer model;
    late HermesToolsRepository tools;
    final turns = <List<String>>[];

    setUpAll(() async {
      if (url == null) return;
      model = await _serveScriptedModel(
        command: 'true',
        onTurn: (_, names) {
          if (names.isNotEmpty) turns.add(names);
        },
      );
      await client.raw.createProfileEndpointApiProfilesPost(
        profileCreate: ProfileCreate(name: profile, noSkills: true),
      );
      await client.raw.updateConfigRawApiConfigRawPut(
        profile: profile,
        rawConfigUpdate: RawConfigUpdate(
          yamlText:
              '''
model:
  default: "scripted"
  provider: "custom"
  base_url: "http://127.0.0.1:${model.port}/v1"
  api_key: "scripted"
  context_length: 131072
''',
        ),
      );
      tools = HermesToolsRepository(
        client.raw,
        profile: resolvedProfile(profile),
      );
    });

    tearDownAll(() async {
      if (url == null) return;
      try {
        await client.raw.deleteProfileEndpointApiProfilesNameDelete(
          name: profile,
        );
      } finally {
        await model.close(force: true);
      }
    });

    T value<T>(ToolsResult<T> result) {
      expect(result, isA<ToolsOk<T>>(), reason: '$result');
      return (result as ToolsOk<T>).value;
    }

    Toolset row(ToolsetList list, String name) =>
        list.toolsets.singleWhere((t) => t.name == name);

    test('a switch is answered and read back, and "available" follows '
        '"enabled"', () async {
      final before = row(value(await tools.list()), 'todo');
      expect(before.enabled, isTrue);

      final off = value(await tools.switchToolset('todo', enabled: false));
      expect(off.enabled, isFalse);
      expect(off.postSetupStarted, isNull);
      expect(row(value(await tools.list()), 'todo').enabled, isFalse);
      final raw = (await client.raw.getToolsetsApiToolsToolsetsGet(
        profile: profile,
      )).data!;
      final rawRow = (raw as List).cast<Map<String, dynamic>>().singleWhere(
        (r) => r['name'] == 'todo',
      );
      expect(rawRow['available'], false);

      final on = value(await tools.switchToolset('todo', enabled: true));
      expect(on.enabled, isTrue);
      expect(row(value(await tools.list()), 'todo').enabled, isTrue);
    });

    test('a provider, a key, a model and a terminal backend are answered '
        'and read back', () async {
      final config = value(await tools.config('image_gen'));
      // The provider is chosen by name, with a built-in catalog: a row whose
      // tag speaks of a live catalog would make Hermes call the provider with
      // the fake key on a machine with a network. The check comes before
      // anything is saved.
      final provider = config.providers.singleWhere(
        (p) => p.name == 'FAL.ai',
        orElse: () => throw TestFailure('image_gen has no FAL.ai provider'),
      );
      expect(provider.tag ?? '', isNot(contains('live catalog')));
      expect(provider.envVars, hasLength(1));
      value(await tools.pickProvider('image_gen', provider.name));
      final saved = value(
        await tools.saveEnv('image_gen', {
          provider.envVars.single.key: 'demo-0000',
        }),
      );
      expect(value(await tools.models('image_gen')).hasModels, isTrue);
      final key = provider.envVars.single.key;
      expect(saved.saved, [key]);
      expect(saved.isSet[key], isTrue);
      // A blank value is skipped, never cleared.
      final blank = value(await tools.saveEnv('image_gen', {key: ''}));
      expect(blank.saved, isEmpty);
      expect(blank.skipped, [key]);
      expect(blank.isSet[key], isTrue);

      final after = value(await tools.config('image_gen'));
      final active = after.providers.singleWhere((p) => p.isActive);
      expect(active.name, provider.name);
      expect(active.envVars.single.isSet, isTrue);
      expect(after.activeProvider, provider.name);

      // The catalog is read again: saving the key can change it.
      final fresh = value(await tools.models('image_gen'));
      expect(fresh.hasModels, isTrue);
      final other = fresh.models.firstWhere((m) => m.id != fresh.current);
      value(await tools.pickModel('image_gen', other.id));
      expect(value(await tools.models('image_gen')).current, other.id);
      expect(
        await tools.pickModel('image_gen', 'no-such-model'),
        isA<ToolsRefused<void>>(),
      );

      value(await tools.pickTerminalBackend('docker'));
      expect(value(await tools.terminalBackends()).active, 'docker');
      value(await tools.pickTerminalBackend('local'));
      expect(value(await tools.terminalBackends()).active, 'local');
      expect(
        await tools.pickTerminalBackend('no-such-backend'),
        isA<ToolsRefused<void>>(),
      );
    });

    test(
      'a switch reaches a chat started after it, and not one already open',
      () async {
        HermesGatewayTransport connect() {
          final transport = HermesGatewayTransport(
            connect: hermesGatewayConnect(
              baseUrl: url!,
              authRequired: false,
              api: client,
            ),
          );
          addTearDown(transport.close);
          return transport;
        }

        Future<(List<String>, String)> send(
          HermesGatewayTransport transport, {
          String? threadId,
        }) async {
          turns.clear();
          final events = await transport
              .send(threadId: threadId, profile: profile, text: 'Hello.')
              .toList();
          expect((events.last as ReplyCompleted).failed, isFalse);
          expect(turns, isNotEmpty);
          final names = turns.reduce((a, b) => a.length >= b.length ? a : b);
          final bound = events.whereType<ThreadBound>();
          return (names, bound.isEmpty ? '' : bound.first.threadId);
        }

        value(await tools.switchToolset('terminal', enabled: true));
        final open = connect();
        final (first, threadId) = await send(open);
        expect(first, contains('terminal'));

        value(await tools.switchToolset('terminal', enabled: false));
        final (same, _) = await send(open, threadId: threadId);
        expect(same, contains('terminal'), reason: 'the open chat keeps it');
        final (fresh, _) = await send(connect());
        expect(fresh, isNotEmpty);
        expect(fresh, isNot(contains('terminal')));

        value(await tools.switchToolset('terminal', enabled: true));
        final (back, _) = await send(connect());
        expect(back, contains('terminal'));
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }, skip: skip);

  group('requests scoped to a second profile (no model call)', () {
    final profile = 'contract-scope-${DateTime.now().millisecondsSinceEpoch}';
    late HermesPluginManagerRepository plugins;

    setUpAll(() async {
      if (url == null) return;
      await client.raw.createProfileEndpointApiProfilesPost(
        profileCreate: ProfileCreate(name: profile, noSkills: true),
      );
    });

    tearDownAll(() async {
      if (url == null) return;
      await client.raw.deleteProfileEndpointApiProfilesNameDelete(
        name: profile,
      );
    });

    setUp(() => plugins = HermesPluginManagerRepository(client.raw));

    test('servers that ignore the profile still answer', () async {
      final cron = HermesCronRepository(client.raw);

      expect((await cron.deliveryTargets(profile: profile)).first.id, 'local');
      await cron.blueprints(profile: profile);
      expect(await plugins.forProfile(profile).load(), isNotEmpty);
    }, skip: skip);

    Future<bool> hubTakesProfile() async {
      try {
        await client.raw.getPluginsHubApiDashboardPluginsHubGet(
          profile: 'no-such-profile',
        );
        return false;
      } on DioException catch (e) {
        if (e.response?.statusCode == 404) return true;
        rethrow;
      }
    }

    test('the hub and plugin visibility follow the profile', () async {
      if (!await hubTakesProfile()) return;
      final scoped = plugins.forProfile(profile);
      bool hidden(List<InstalledPlugin> list, String name) =>
          list.any((p) => p.name == name && p.hidden);
      final ownHub = await plugins.load();
      final plugin = (await scoped.load()).firstWhere(
        (p) => !p.hidden && !hidden(ownHub, p.name),
      );

      expect((await scoped.setHidden(plugin.name, true)).ok, isTrue);

      expect(hidden(await scoped.load(), plugin.name), isTrue);
      expect(hidden(await plugins.load(), plugin.name), isFalse);
    }, skip: skip);
  });

  group('server files (read only)', () {
    // Only GETs on /api/fs: nothing is written or deleted on the backend. The
    // checks read the folder the dashboard itself runs in, so they hold on
    // whatever files it has. The cases that need a particular file (a `.env`
    // for 403, a locked database for 409) are in the group on a made-up
    // folder below; an SSH workspace is not covered (no second machine).
    late HermesFilesRepository files;
    late ServerPath cwd;

    T value<T>(FilesResult<T> r) {
      expect(r, isA<FilesOk<T>>(), reason: 'the route answered: $r');
      return (r as FilesOk<T>).value;
    }

    setUp(() async {
      files = HermesFilesRepository(
        client,
        profile: resolvedProfile('default'),
      );
      cwd = value(await files.defaultCwd());
      // The page never leaves the start folder's repository; here the start
      // folder itself stands in, so the boundary is exercised on real rows.
      files.highestFolder = cwd;
    });

    test(
      'the probe finds the routes, and the start folder is absolute',
      () async {
        expect(await files.probe(), isA<FilesOk<void>>());
      },
    );

    test('git-root answers a folder or null', () async {
      value(await files.gitRoot(cwd));
    });

    test('the listing parses, with no row skipped', () async {
      final listing = value(await files.list(cwd));
      expect(listing.skipped, 0);
      final firstFile = listing.entries.indexWhere((e) => !e.isDirectory);
      final lastFolder = listing.entries.lastIndexWhere((e) => e.isDirectory);
      if (firstFile >= 0 && lastFolder >= 0) {
        expect(lastFolder, lessThan(firstFile), reason: 'folders come first');
      }
    });

    test(
      'a missing folder and a file asked for as a folder are failures',
      () async {
        final missing = ServerPath.tryParse(
          '${cwd.value}/contract-check-missing',
        )!;
        final answer = await files.list(missing);
        expect(
          answer,
          isA<FilesFailed<FsListing>>(),
          reason: 'a 200 with ENOENT is not an empty folder',
        );
        expect((answer as FilesFailed<FsListing>).kind, FilesFailure.missing);

        final listing = value(await files.list(cwd));
        final file = listing.entries.where((e) => !e.isDirectory).firstOrNull;
        if (file != null) {
          final asFolder = await files.list(file.path);
          expect(
            asFolder,
            isA<FilesFailed<FsListing>>().having(
              (f) => f.kind,
              'kind',
              FilesFailure.notAFile,
            ),
          );
        }
      },
    );

    test('a profile the server does not have is badRequest', () async {
      final other = HermesFilesRepository(
        client,
        profile: resolvedProfile('contract-check-missing-profile'),
      );
      final answer = await other.list(cwd);
      expect(answer, isA<FilesFailed<FsListing>>());
      expect((answer as FilesFailed<FsListing>).kind, FilesFailure.badRequest);
    });

    test('a file reads as text and downloads with its length', () async {
      final listing = value(await files.list(cwd));
      final file = listing.entries.where((e) => !e.isDirectory).firstOrNull;
      if (file == null) {
        markTestSkipped('the backend folder holds no file to read');
        return;
      }
      final text = await files.readText(file.path);
      if (text case FilesOk(:final value)) {
        expect(value.byteSize, greaterThanOrEqualTo(0));
        expect(value.truncated, isA<bool>());
      } else {
        // A secret name or a database in use: a kind, not an exception.
        expect(text, isA<FilesFailed<FsTextFile>>());
      }

      final dir = Directory.systemTemp.createTempSync('contract-files');
      addTearDown(() => dir.deleteSync(recursive: true));
      final out = File('${dir.path}/download');
      final sink = out.openWrite();
      final result = await files.download(file.path, sink: sink);
      await sink.close();
      if (result case FilesOk(:final value) when value.declined) {
        // From 50 MB the repository stops after the headers and asks.
        expect(out.lengthSync(), 0);
        expect(value.contentLength, greaterThanOrEqualTo(kLargeDownloadBytes));
      } else if (result case FilesOk(:final value)) {
        expect(out.lengthSync(), value.bytes);
        // A local profile answers a Content-Length; an SSH workspace none.
        expect(value.contentLength, anyOf(isNull, value.bytes));
      } else {
        expect(result, isA<FilesFailed<FsDownload>>());
      }
    });
  }, skip: skip);

  group('server files on a made-up folder (local backend)', () {
    // Writes only into a folder this test creates (and deletes) under the
    // system temp directory, or under HERMES_DEV_FILES_ROOT when the backend
    // is locked to one. Needs a backend on this machine; the live-database
    // cases also need HERMES_DEV_HOME, the backend's state folder.
    late Directory dir;
    late Directory proj;
    late HermesFilesRepository files;
    late Dio raw;
    final filesRoot = Platform.environment['HERMES_DEV_FILES_ROOT'];
    final home = Platform.environment['HERMES_DEV_HOME'];

    T value<T>(FilesResult<T> r) {
      expect(r, isA<FilesOk<T>>(), reason: 'the route answered: $r');
      return (r as FilesOk<T>).value;
    }

    FilesFailure kind<T>(FilesResult<T> r) {
      expect(r, isA<FilesFailed<T>>(), reason: 'the route answered: $r');
      return (r as FilesFailed<T>).kind;
    }

    ServerPath at(String path) => ServerPath.tryParse(path)!;

    setUp(() async {
      if (url == null) return;
      final parent = filesRoot == null
          ? Directory.systemTemp
          : Directory(filesRoot);
      final made = await parent.createTemp('hermes-files-');
      addTearDown(() => made.delete(recursive: true));
      dir = Directory(made.resolveSymbolicLinksSync());
      proj = await Directory('${dir.path}/proj').create();
      await Directory('${proj.path}/src').create();
      await Directory('${proj.path}/empty').create();
      await Directory('${proj.path}/real').create();
      await Link('${proj.path}/link').create('${proj.path}/real');
      await Directory('${dir.path}/plain').create();
      await File('${proj.path}/src/main.py').writeAsString('print(1)\n');
      await File('${proj.path}/README.md').writeAsString('hi\n');
      await File('${proj.path}/.env').writeAsString('SECRET=1\n');
      await File('${proj.path}/blob.bin')
          .writeAsBytes([for (var i = 0; i < 2000; i++) i % 256]);
      await File('${proj.path}/big.txt').writeAsString('line\n' * 150000);
      files = HermesFilesRepository(client, profile: resolvedProfile('default'))
        ..highestFolder = at(dir.path);
      raw = Dio(
        BaseOptions(
          baseUrl: url,
          headers: {'X-Hermes-Session-Token': ?sessionToken},
          validateStatus: (_) => true,
        ),
      );
    });

    test('a listing puts folders first, shows a symlinked folder as a file, '
        'keeps dot entries and hides secret names', () async {
      await Directory('${proj.path}/.git').create();
      await File('${proj.path}/.dotnote').writeAsString('x');
      final listing = value(await files.list(at(proj.path)));
      expect(listing.skipped, 0);
      final byName = {for (final e in listing.entries) e.name: e};
      expect(
        byName.keys,
        containsAll(['src', 'empty', 'real', 'link', 'README.md', '.dotnote']),
      );
      expect(byName.keys, isNot(contains('.env')));
      expect(byName.keys, isNot(contains('.git')));
      expect(byName['link']!.isDirectory, isFalse, reason: 'the symlink');
      expect(byName['real']!.isDirectory, isTrue);
      final names = listing.entries.map((e) => e.name).toList();
      final lastFolder = listing.entries.lastIndexWhere((e) => e.isDirectory);
      final firstFile = listing.entries.indexWhere((e) => !e.isDirectory);
      expect(lastFolder, lessThan(firstFile), reason: '$names');
      expect(byName['README.md']!.path.value, '${proj.path}/README.md');
    });

    test('an empty folder is an empty listing, a symlink path lists its '
        'target, a missing folder and a file are failures', () async {
      expect(
        value(await files.list(at('${proj.path}/empty'))).entries,
        isEmpty,
      );
      await File('${proj.path}/real/inside.txt').writeAsString('x');
      expect(
        value(await files.list(at('${proj.path}/link'))).entries
            .map((e) => e.name),
        ['inside.txt'],
      );
      expect(
        kind(await files.list(at('${proj.path}/nope'))),
        FilesFailure.missing,
      );
      expect(
        kind(await files.list(at('${proj.path}/README.md'))),
        FilesFailure.notAFile,
      );
    });

    test('read-text: text, truncated, binary, and every refusal', () async {
      final md = value(await files.readText(at('${proj.path}/README.md')));
      expect(md.text, 'hi\n');
      expect(md.language, 'markdown');
      expect(md.byteSize, 3);
      expect(md.truncated, isFalse);
      expect(md.binary, isFalse);

      final big = value(await files.readText(at('${proj.path}/big.txt')));
      expect(big.byteSize, 750000);
      expect(big.truncated, isTrue);
      expect(utf8.encode(big.text), hasLength(512 * 1024));

      final bin = value(await files.readText(at('${proj.path}/blob.bin')));
      expect(bin.binary, isTrue);
      expect(bin.byteSize, 2000);

      expect(
        kind(await files.readText(at('${proj.path}/src'))),
        FilesFailure.notAFile,
      );
      expect(
        kind(await files.readText(at('${proj.path}/link'))),
        FilesFailure.notAFile,
        reason: 'a symlinked folder is a directory to stat',
      );
      expect(
        kind(await files.readText(at('${proj.path}/.env'))),
        // A locked deployment answers a secret name with the boundary 403.
        filesRoot == null ? FilesFailure.notAllowed : FilesFailure.fixedFolder,
      );
      expect(
        kind(await files.readText(at('${proj.path}/nope.txt'))),
        FilesFailure.missing,
      );
    });

    test('download names the file and its length, and refuses a secret, a '
        'folder and a missing file', () async {
      final out = File('${dir.path}/out');
      final sink = out.openWrite();
      final result = await files.download(
        at('${proj.path}/README.md'),
        sink: sink,
      );
      await sink.close();
      final done = value(result);
      expect(done.declined, isFalse);
      expect(out.readAsStringSync(), 'hi\n');
      expect(done.contentLength, 3);

      final headers = await raw.get<List<int>>(
        '/api/fs/download',
        queryParameters: {
          'path': '${proj.path}/README.md',
          'profile': 'default',
        },
        options: Options(responseType: ResponseType.bytes),
      );
      expect(headers.statusCode, 200);
      expect(headers.headers.value('content-length'), '3');
      expect(
        headers.headers.value('content-disposition'),
        'attachment; filename="README.md"',
      );

      for (final (name, status) in [
        ('.env', 403),
        ('src', 400),
        ('nope', 404),
      ]) {
        final r = await raw.get<Object>(
          '/api/fs/download',
          queryParameters: {'path': '${proj.path}/$name', 'profile': 'default'},
        );
        expect(r.statusCode, status, reason: name);
        expect((r.data as Map)['detail'], isA<String>());
      }
    });

    test(
      'a database a live connection holds is 409 on read-text and '
      'download',
      () async {
        final db = '$home/state.db';
        final rpc = GatewayRpcClient(
          await hermesGatewayConnect(
            baseUrl: url!,
            authRequired: false,
            api: client,
          )(),
        );
        addTearDown(rpc.close);
        final created = await rpc.request('session.create', {
          'profile': 'default',
          'source': 'hermes_app',
        });
        addTearDown(
          () => rpc
              .request('session.close', {'session_id': created['session_id']})
              .then((_) {}, onError: (Object _) {}),
        );

        final any = HermesFilesRepository(
          client,
          profile: resolvedProfile('default'),
        );
        expect(kind(await any.readText(at(db))), FilesFailure.busy);
        final sink = File('${dir.path}/db').openWrite();
        final download = await any.download(at(db), sink: sink);
        await sink.close();
        expect(kind(download), FilesFailure.busy);
        final r = await raw.get<Object>(
          '/api/fs/download',
          queryParameters: {'path': db, 'profile': 'default'},
        );
        expect(r.statusCode, 409);
        expect((r.data as Map)['detail'], contains('connection'));
      },
      skip: home == null
          ? 'set HERMES_DEV_HOME'
          : filesRoot != null
          ? 'the state folder is outside the files root'
          : null,
    );

    test('with the files root set, the start folder is outside it: its first '
        'list is the fixed-folder 403, git-root and default-cwd still answer, '
        'and a folder inside lists', () async {
      final any = HermesFilesRepository(
        client,
        profile: resolvedProfile('default'),
      );
      final start = value(await any.defaultCwd());
      expect(start.isWithin(at(filesRoot!)), isFalse);
      expect(kind(await any.list(start)), FilesFailure.fixedFolder);
      expect(kind(await any.readText(start)), FilesFailure.fixedFolder);
      expect(value(await any.gitRoot(start)), anyOf(isNull, isA<ServerPath>()));
      expect(value(await any.list(at(proj.path))).entries, isNotEmpty);
    }, skip: filesRoot == null ? 'set HERMES_DEV_FILES_ROOT' : null);

    test('a profile the server does not have is 404 with the profile in the '
        'detail, an invalid name is 400', () async {
      Future<Response<Object>> list(String profile) => raw.get<Object>(
        '/api/fs/list',
        queryParameters: {'path': proj.path, 'profile': profile},
      );
      final missing = await list('contract-check-missing-profile');
      expect(missing.statusCode, 404);
      expect(
        (missing.data as Map)['detail'],
        startsWith("Profile 'contract-check-missing-profile'"),
      );
      final invalid = await list('../bad name');
      expect(invalid.statusCode, 400);
      expect((invalid.data as Map)['detail'], isA<String>());

      final other = HermesFilesRepository(
        client,
        profile: resolvedProfile('../bad name'),
      );
      expect(kind(await other.list(at(proj.path))), FilesFailure.badRequest);
      final ghost = HermesFilesRepository(
        client,
        profile: resolvedProfile('contract-check-missing-profile'),
      );
      expect(kind(await ghost.defaultCwd()), FilesFailure.badRequest);
    });

    test('default-cwd is the same with or without a profile, git-root finds '
        'the nearest repository and answers null outside one', () async {
      final start = value(await files.defaultCwd());
      final bare =
          ((await client.raw.fsDefaultCwdApiFsDefaultCwdGet()).data! as Map)
              .cast<String, Object?>();
      expect(bare['cwd'], start.value);
      expect(bare['branch'], isA<String>());

      await Directory('${proj.path}/.git').create();
      expect(
        value(await files.gitRoot(at('${proj.path}/src')))?.value,
        proj.path,
      );
      expect(value(await files.gitRoot(at(proj.path)))?.value, proj.path);
      // A path that does not exist still answers its nearest repository.
      expect(
        value(await files.gitRoot(at('${proj.path}/nope')))?.value,
        proj.path,
      );
      var outside = Directory('${dir.path}/plain');
      String? ancestor;
      for (var d = outside; d.parent.path != d.path; d = d.parent) {
        if (Directory('${d.path}/.git').existsSync()) {
          ancestor = d.path;
          break;
        }
      }
      expect(
        value(await files.gitRoot(at('${dir.path}/plain')))?.value,
        ancestor,
      );
    });
  }, skip: skip);

  group('session export on a scripted model (no paid model call)', () {
    // GET /api/sessions/{id}/export?profile= : one session as one JSON object.
    // The model is scripted on the loopback interface, so no turn costs
    // anything; the profile is a throwaway one, deleted after. Raw answers go
    // to `$HERMES_DEV_RECORD/session-export-<case>.json` for refreshing
    // `test/fixtures/session_export/` after scrubbing.
    final profile = 'contract-export-${DateTime.now().millisecondsSinceEpoch}';
    final record = Platform.environment['HERMES_DEV_RECORD'];
    late HttpServer model;
    late Directory scratch;
    late Dio raw;
    late _GatewayTap tap;

    setUpAll(() async {
      if (url == null) return;
      raw = Dio(
        BaseOptions(
          baseUrl: url,
          headers: {'X-Hermes-Session-Token': ?sessionToken},
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
        ),
      );
      final made = await Directory.systemTemp.createTemp('hermes-export-');
      scratch = Directory(made.resolveSymbolicLinksSync());
      File('${scratch.path}/notes.md').writeAsStringSync('# Plan\nWater\n');
      model = await _serveScriptedModel(
        reasoning: 'The user wants a quick answer, so I will be brief.',
        scripts: {
          'Use tools': [
            [
              {
                'name': 'read_file',
                'args': {'path': 'notes.md'},
              },
            ],
          ],
          'Many reads': [
            for (var step = 0; step < 4; step++)
              [
                for (var i = 0; i < 3; i++)
                  {
                    'name': 'read_file',
                    'args': {
                      'path': 'notes.md',
                      'offset': step * 3 + i + 1,
                      'limit': 1,
                    },
                  },
              ],
          ],
        },
      );
      await client.raw.createProfileEndpointApiProfilesPost(
        profileCreate: ProfileCreate(name: profile, noSkills: true),
      );
      await client.raw.updateConfigRawApiConfigRawPut(
        profile: profile,
        rawConfigUpdate: RawConfigUpdate(
          yamlText:
              '''
model:
  default: "scripted"
  provider: "custom"
  base_url: "http://127.0.0.1:${model.port}/v1"
  api_key: "scripted"
  context_length: 131072
''',
        ),
      );
      tap = _GatewayTap(
        GatewayRpcClient(
          await hermesGatewayConnect(
            baseUrl: url,
            authRequired: false,
            api: client,
          )(),
        ),
      );
    });

    tearDownAll(() async {
      if (url == null) return;
      try {
        await tap.close();
        await client.raw.deleteProfileEndpointApiProfilesNameDelete(
          name: profile,
        );
      } finally {
        await model.close(force: true);
        await scratch.delete(recursive: true);
      }
    });

    /// A chat of [prompts], one turn each.
    Future<({String runtime, String stored})> chat(List<String> prompts) async {
      final created = await tap.rpc.request('session.create', {
        'profile': profile,
        'source': 'hermes_app',
        'cwd': scratch.path,
        'cwd_explicit': true,
      });
      final runtime = created['session_id'] as String;
      final stored = created['stored_session_id'] as String;
      addTearDown(
        () => tap.rpc
            .request('session.close', {'session_id': runtime})
            .then((_) {}, onError: (Object _) {}),
      );
      var completed = 0;
      for (final prompt in prompts) {
        await tap.rpc.request('prompt.submit', {
          'session_id': runtime,
          'text': prompt,
        });
        completed++;
        await tap.until(
          () =>
              tap.types(runtime).where((t) => t == 'message.complete').length >=
                  completed &&
              tap.idleAfterComplete(runtime),
          'the turn "$prompt" to settle',
        );
      }
      return (runtime: runtime, stored: stored);
    }

    /// The export of [id], as the server sent it.
    Future<_Answer> export(
      String id, {
      String? asProfile,
      required String name,
      String method = 'GET',
      String? path,
    }) async {
      final response = await raw.request<List<int>>(
        path ?? '/api/sessions/${Uri.encodeComponent(id)}/export',
        queryParameters: {'profile': ?asProfile},
        options: Options(method: method),
      );
      final headers = {
        for (final entry in response.headers.map.entries)
          entry.key.toLowerCase(): entry.value.join(', '),
      };
      final body = Uint8List.fromList(response.data ?? const []);
      if (record != null) {
        File('$record/session-export-$name.json').writeAsStringSync(
          jsonEncode({
            'status': response.statusCode,
            'headers': headers,
            'body': utf8.decode(body, allowMalformed: true),
          }),
        );
      }
      return (status: response.statusCode!, headers: headers, body: body);
    }

    Map<String, dynamic> object(_Answer answer) =>
        jsonDecode(utf8.decode(answer.body)) as Map<String, dynamic>;

    List<Map<String, dynamic>> rows(Map<String, dynamic> body) =>
        (body['messages'] as List).cast<Map<String, dynamic>>();

    void expectJsonStream(_Answer got) {
      expect(got.status, 200);
      expect(got.headers['content-type'], startsWith('application/json'));
      // Streamed: the total is unknown while it downloads, and the server
      // names no file.
      expect(got.headers, isNot(contains('content-length')));
      expect(got.headers, isNot(contains('content-disposition')));
      expect(got.headers['transfer-encoding'], 'chunked');
    }

    test(
      'a short chat is one JSON object: the session row and its messages',
      () async {
        final made = await chat(['Say hello.']);

        final got = await export(
          made.stored,
          asProfile: profile,
          name: 'short',
        );

        expectJsonStream(got);
        final body = object(got);
        expect(body['id'], made.stored);
        // Every column of the session row, resolved as `get_session` does:
        // `model_config` and `tool_names` are JSON text, not objects.
        expect(body['profile_name'], profile);
        expect(body['message_count'], 2);
        expect(body['rewind_count'], 0);
        expect(body['started_at'], isA<num>());
        expect(body['system_prompt'], isA<String>());
        expect(body['tool_names'], isA<String>());
        expect(body['messages'], isA<List<dynamic>>());
        final messages = rows(body);
        expect(messages.map((m) => m['role']), ['user', 'assistant']);
        expect(messages.first['content'], 'Say hello.');
        expect(messages.last['content'], 'Done.');
        for (final message in messages) {
          expect(message['id'], isA<int>());
          expect(message['session_id'], made.stored);
          expect(message['timestamp'], isA<num>());
          expect(message['role'], isA<String>());
          expect(message, containsPair('active', 1));
          expect(message, containsPair('compacted', 0));
        }
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'a chat with tool calls and reasoning keeps both on its rows',
      () async {
        final made = await chat(['Use tools. Think first.']);

        final got = await export(
          made.stored,
          asProfile: profile,
          name: 'tools',
        );

        expectJsonStream(got);
        final messages = rows(object(got));
        final called = messages.firstWhere((m) => m['tool_calls'] != null);
        expect(called['role'], 'assistant');
        expect(called['tool_calls'], isA<List<dynamic>>());
        expect(
          ((called['tool_calls'] as List).first as Map)['function'],
          containsPair('name', 'read_file'),
        );
        final result = messages.firstWhere((m) => m['role'] == 'tool');
        expect(result['tool_call_id'], isA<String>());
        expect(result['tool_name'], 'read_file');
        expect(
          messages.any(
            (m) =>
                m['reasoning'] != null ||
                m['reasoning_content'] != null ||
                m['reasoning_details'] != null,
          ),
          isTrue,
        );
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'an undone turn stays in the export with active 0',
      () async {
        final made = await chat(['Say hello.', 'Say hello again.']);
        final undone = await tap.rpc.request('session.undo', {
          'session_id': made.runtime,
        });
        expect(undone['removed'], greaterThan(0));

        final got = await export(
          made.stored,
          asProfile: profile,
          name: 'undone',
        );

        expectJsonStream(got);
        final messages = rows(object(got));
        expect(object(got)['rewind_count'], 1);
        expect(object(got)['message_count'], 2, reason: 'the active rows');
        expect(messages, hasLength(4), reason: 'the undone turn is kept');
        expect(
          messages.where((m) => m['active'] == 0).map((m) => m['compacted']),
          everyElement(0),
        );
        expect(messages.where((m) => m['active'] == 1), hasLength(2));
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'a compressed chat keeps its archived rows with compacted 1',
      () async {
        final made = await chat([
          'Many reads 0 [[tokens=120000]]',
          'Many reads 1 [[tokens=120000]]',
        ]);
        final compressed = await tap.rpc.request('session.compress', {
          'session_id': made.runtime,
        });
        expect(compressed['status'], 'compressed');

        final got = await export(
          made.stored,
          asProfile: profile,
          name: 'compacted',
        );

        expectJsonStream(got);
        final messages = rows(object(got));
        // Three kinds of rows: archived by the compaction (`compacted` 1,
        // inactive), inactive rows the compaction replaced, and the active
        // transcript, whose summary row alone carries `_compressed_summary`.
        expect(
          messages.where((m) => m['compacted'] == 1).map((m) => m['active']),
          allOf(isNotEmpty, everyElement(0)),
        );
        expect(
          messages.where((m) => m['active'] == 0 && m['compacted'] == 0),
          isNotEmpty,
        );
        expect(messages.where((m) => m['active'] == 1), isNotEmpty);
        // 0.23 keeps the summary on the archived rows as well as the active
        // handoff row, so more than one row can carry it.
        expect(
          messages.where((m) => m['_compressed_summary'] == true),
          isNotEmpty,
        );
        expect(
          messages.length,
          greaterThan(object(got)['message_count'] as int),
        );
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    group('a branch names its parent', () {
      // `session.branch_whole` copies a chat; Hermes marks the copy with
      // `_branched_from` in its `model_config`, and the session rows lift it
      // out. `chat-branch-header` reads the marker from the list and the
      // single row and asks `latest-descendant` for the parent.
      Future<({int status, Map<String, dynamic> body})> getJson(
        String path,
      ) async {
        final response = await raw.get<List<int>>(
          path,
          queryParameters: {'profile': profile},
        );
        final body = jsonDecode(utf8.decode(response.data ?? const []));
        return (
          status: response.statusCode!,
          body: body is Map
              ? Map<String, dynamic>.from(body)
              : const <String, dynamic>{},
        );
      }

      Future<Map<String, dynamic>?> listed(String id) async {
        final page = await getJson('/api/sessions?limit=100&order=recent');
        return [
          for (final row in (page.body['sessions'] as List? ?? const []))
            if (row is Map<String, dynamic> && row['id'] == id) row,
        ].firstOrNull;
      }

      Future<({String stored, String parent})> branchOf(String parent) async {
        final result = await tap.rpc.request('session.branch_whole', {
          'session_id': parent,
        });
        final stored = result['stored_session_id'] as String;
        addTearDown(
          () =>
              HermesChatRepository(client.raw)
                  .deleteThread(stored, profile: profile)
                  .then((_) {}, onError: (Object _) {}),
        );
        unawaited(
          tap.rpc
              .request('session.close', {'session_id': result['session_id']})
              .then((_) {}, onError: (Object _) {}),
        );
        return (stored: stored, parent: result['parent'] as String);
      }

      test(
        'the list row and the single row carry _branched_from, the parent '
        'does not, and the repository reads it',
        () async {
          final parent = await chat(['Say hello.']);
          final branch = await branchOf(parent.runtime);

          expect(branch.parent, parent.stored);
          final row = await listed(branch.stored);
          expect(row, isNotNull);
          expect(row!['_branched_from'], parent.stored);
          expect(row, isNot(contains('_reset_from')));
          final detail = await getJson(
            '/api/sessions/${Uri.encodeComponent(branch.stored)}',
          );
          expect(detail.status, 200);
          expect(detail.body['_branched_from'], parent.stored);
          final parentRow = await listed(parent.stored);
          expect(parentRow?['_branched_from'], isNull);

          final threads = await HermesChatRepository(client.raw)
              .loadThreads(profile: profile, limit: 100);
          String? parentOf(String id) =>
              threads.firstWhere((t) => t.id == id).branchParentId;
          expect(parentOf(branch.stored), parent.stored);
          expect(parentOf(parent.stored), isNull);
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 2)),
      );

      test(
        'a deleted parent leaves the marker, and latest-descendant answers '
        '404 "Session not found" for it',
        () async {
          final parent = await chat(['Say hello.']);
          final branch = await branchOf(parent.runtime);
          final path =
              '/api/sessions/${Uri.encodeComponent(parent.stored)}'
              '/latest-descendant';

          final found = await getJson(path);
          expect(found.status, 200);
          expect(found.body['session_id'], parent.stored);
          expect(found.body['changed'], false);

          await HermesChatRepository(client.raw)
              .deleteThread(parent.stored, profile: profile);

          final gone = await getJson(path);
          expect(gone.status, 404);
          expect(gone.body['detail'], 'Session not found');
          final row = await listed(branch.stored);
          expect(row?['_branched_from'], parent.stored);
          expect(row?['parent_session_id'], isNull);
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 2)),
      );

      test(
        'a compressed parent: what its list row carries against the marker',
        () async {
          final parent = await chat([
            'Many reads 0 [[tokens=120000]]',
            'Many reads 1 [[tokens=120000]]',
          ]);
          final branch = await branchOf(parent.runtime);
          final compressed = await tap.rpc.request('session.compress', {
            'session_id': parent.runtime,
          });
          expect(compressed['status'], 'compressed');

          final page = await getJson('/api/sessions?limit=100&order=recent');
          final chain = [
            for (final row in (page.body['sessions'] as List))
              if (row is Map<String, dynamic> &&
                  (row['id'] == parent.stored ||
                      row['_lineage_root_id'] == parent.stored))
                row,
          ];
          // One row stands for the parent's chain; whichever session it names
          // as its id, the marker's value is that row's id or its root.
          expect(chain, hasLength(1));
          expect([
            chain.single['id'],
            chain.single['_lineage_root_id'],
          ], contains(parent.stored));
          final row = await listed(branch.stored);
          expect(row?['_branched_from'], parent.stored);
          final latest = await getJson(
            '/api/sessions/${Uri.encodeComponent(parent.stored)}'
            '/latest-descendant',
          );
          expect(latest.status, 200);
          expect(latest.body['session_id'], chain.single['id']);
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 3)),
      );
    });

    test(
      'an unambiguous prefix finds the chat, an unknown id is a 404 '
      '"Session not found"',
      () async {
        final made = await chat(['Say hello.']);

        final byPrefix = await export(
          made.stored.substring(0, made.stored.length - 1),
          asProfile: profile,
          name: 'prefix',
        );
        expect(byPrefix.status, 200);
        expect(object(byPrefix)['id'], made.stored);

        final unknown = await export(
          'no-such-chat',
          asProfile: profile,
          name: 'unknown_id',
        );
        expect(unknown.status, 404);
        expect(unknown.headers['content-type'], startsWith('application/json'));
        expect(object(unknown), {'detail': 'Session not found'});

        // Chats of another profile are not found in this one's store.
        final elsewhere = await export(
          made.stored,
          asProfile: 'default',
          name: 'other_profile',
        );
        expect(elsewhere.status, 404);
        expect(object(elsewhere), {'detail': 'Session not found'});
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'an unknown profile is a 404 "Profile \'…\' does not exist.", a bad name '
      'a 400',
      () async {
        final missing = await export(
          'no-such-chat',
          asProfile: 'contract-export-missing',
          name: 'unknown_profile',
        );
        expect(missing.status, 404);
        expect(object(missing), {
          'detail': "Profile 'contract-export-missing' does not exist.",
        });

        final bad = await export(
          'no-such-chat',
          asProfile: 'Bad Name!',
          name: 'invalid_profile',
        );
        expect(bad.status, 400);
        expect(object(bad)['detail'], contains('is not a valid profile name'));
      },
      skip: skip,
    );

    test('a wrong route or method is not the export', () async {
      final post = await export(
        'no-such-chat',
        asProfile: profile,
        method: 'POST',
        name: 'wrong_method',
      );
      expect(post.status, 405);
      expect(post.headers['allow'], 'GET');
      expect(object(post), {'detail': 'Method Not Allowed'});

      final wrong = await export(
        'no-such-chat',
        path: '/api/sessions/no-such-chat/exports',
        name: 'wrong_route',
      );
      // The text a server without the route answers with, and the one the
      // app cannot tell from a missing chat by status alone.
      expect(wrong.status, 404);
      expect(object(wrong)['detail'], startsWith('No such API endpoint'));
    }, skip: skip);
  });

  group('a queued prompt on a scripted model (no paid model call)', () {
    final profile = 'contract-queued-${DateTime.now().millisecondsSinceEpoch}';
    late HttpServer model;

    setUpAll(() async {
      if (url == null) return;
      // "Hold" makes the first model request of its turn one `sleep 15` tool
      // call, which keeps the turn running for a while with no provider.
      model = await _serveScriptedModel(
        scripts: {
          'Hold': [
            [
              {
                'name': 'terminal',
                'args': {'command': 'sleep 15'},
              },
            ],
          ],
        },
      );
      await client.raw.createProfileEndpointApiProfilesPost(
        profileCreate: ProfileCreate(name: profile, noSkills: true),
      );
      await client.raw.updateConfigRawApiConfigRawPut(
        profile: profile,
        rawConfigUpdate: RawConfigUpdate(
          yamlText:
              '''
model:
  default: "scripted"
  provider: "custom"
  base_url: "http://127.0.0.1:${model.port}/v1"
  api_key: "scripted"
  context_length: 131072
''',
        ),
      );
    });

    tearDownAll(() async {
      if (url == null) return;
      try {
        await client.raw.deleteProfileEndpointApiProfilesNameDelete(
          name: profile,
        );
      } finally {
        await model.close(force: true);
      }
    });

    Future<_GatewayTap> openTap() async {
      final tap = _GatewayTap(
        GatewayRpcClient(
          await hermesGatewayConnect(
            baseUrl: url!,
            authRequired: false,
            api: client,
          )(),
        ),
      );
      addTearDown(tap.close);
      return tap;
    }

    int completions(_GatewayTap tap, String sid) =>
        tap.types(sid).where((t) => t == 'message.complete').length;

    test(
      'session.resume of a session that was created and never given a prompt '
      'answers the same way on every connection',
      () async {
        // A voice turn withdrawn before prompt.submit leaves a chat bound to
        // the id session.create returned: what does Hermes say to a resume?
        final owner = await openTap();
        final created = await owner.rpc.request('session.create', {
          'profile': profile,
          'source': 'hermes_app',
        });
        final stored = created['stored_session_id'] as String;
        Future<String> resume(_GatewayTap tap, [String? id]) async {
          try {
            final resumed = await tap.rpc.request('session.resume', {
              'session_id': id ?? stored,
              'profile': profile,
              'source': 'hermes_app',
            });
            return 'ok live=${resumed['session_id'] == created['session_id']}';
          } on GatewayRpcException catch (error) {
            return 'error ${error.code}';
          }
        }

        final same = await resume(owner);
        final other = await resume(await openTap());
        await owner.close();
        final after = await resume(await openTap());
        // Hermes keeps the session live in its process, so the id works from
        // any connection, even after the one that created it closed. An id it
        // never had (or lost in a restart) is refused with 4007.
        expect(same, 'ok live=true');
        expect(other, 'ok live=true');
        expect(after, 'ok live=true');
        expect(await resume(await openTap(), 'never-created-id'), 'error 4007');
      },
    );

    test(
      'session.resume then prompt.submit with queued true: on an idle chat it '
      'runs, on a running chat it waits for its turn and is never steered or '
      'redirected',
      () async {
        // Idle: the first turn ended, a second connection resumes the chat
        // (the notification's reply path) and submits queued.
        final owner = await openTap();
        final created = await owner.rpc.request('session.create', {
          'profile': profile,
          'source': 'hermes_app',
        });
        final sid = created['session_id'] as String;
        final stored = created['stored_session_id'] as String;
        await owner.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Say hello.',
        });
        await owner.until(
          () => owner.idleAfterComplete(sid),
          'the first turn to settle',
        );

        final idleTap = await openTap();
        final resumed = await idleTap.rpc.request('session.resume', {
          'session_id': stored,
          'profile': profile,
          'source': 'hermes_app',
        });
        expect(resumed['session_id'], sid);
        final idle = await idleTap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Say hello again.',
          'queued': true,
        });
        // ignore: avoid_print
        print('QUEUED-CHECK idle chat: status=${idle['status']}');
        expect(idle['status'], 'streaming');
        await owner.until(
          () => completions(owner, sid) >= 2,
          'the queued prompt on an idle chat to run',
        );

        // Running: a turn is held in a tool call; a second connection resumes
        // it and submits queued.
        final busy = await openTap();
        final second = await busy.rpc.request('session.create', {
          'profile': profile,
          'source': 'hermes_app',
        });
        final bsid = second['session_id'] as String;
        final bstored = second['stored_session_id'] as String;
        final first = await busy.rpc.request('prompt.submit', {
          'session_id': bsid,
          'text': 'Hold this turn.',
        });
        expect(first['status'], 'streaming');
        await busy.until(
          () => busy.types(bsid).contains('tool.start'),
          'the held turn to reach its tool',
        );
        expect(completions(busy, bsid), 0);

        final runningTap = await openTap();
        await runningTap.rpc.request('session.resume', {
          'session_id': bstored,
          'profile': profile,
          'source': 'hermes_app',
        });
        final running = await runningTap.rpc.request('prompt.submit', {
          'session_id': bsid,
          'text': 'Say hello once more.',
          'queued': true,
        });
        // ignore: avoid_print
        print('QUEUED-CHECK running chat: status=${running['status']}');
        // Exactly `queued`: a turn that ended early would answer `streaming`
        // and a fold would answer `steered` or `redirected`; both must fail.
        expect(
          running['status'],
          'queued',
          reason: 'notification-inline-reply design.md depends on it',
        );
        // The held turn ends on its own reply, and the queued prompt runs as
        // a turn of its own after it.
        await busy.until(
          () => completions(busy, bsid) >= 2,
          'the held turn and the queued prompt to complete',
        );
        // Order: the queued prompt's turn starts only after the held turn
        // completed.
        final types = busy.types(bsid);
        final firstComplete = types.indexOf('message.complete');
        expect(
          types.take(firstComplete).where((t) => t == 'message.start'),
          hasLength(1),
          reason: 'no second turn starts before the held turn completes',
        );
        expect(
          types.skip(firstComplete + 1),
          contains('message.start'),
          reason: 'the queued prompt runs as a turn of its own afterwards',
        );
        // ignore: avoid_print
        print(
          'QUEUED-CHECK running chat: ${completions(busy, bsid)} completions, '
          'status=${running['status']}, second turn after first complete',
        );
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'prompt.submit with voice_turn and interrupted starts a turn on an idle '
      'chat and is answered by the busy mode, never as queued input of its '
      'own, on a running one',
      () async {
        final tap = await openTap();
        final created = await tap.rpc.request('session.create', {
          'profile': profile,
          'source': 'hermes_app',
        });
        final sid = created['session_id'] as String;
        final idle = await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Say hello.',
          'voice_turn': true,
          'interrupted': true,
        });
        // ignore: avoid_print
        print('VOICE-CHECK idle chat: status=${idle['status']}');
        expect(idle['status'], 'streaming');
        expect(idle, isNot(contains('voice_stopped')));
        await tap.until(
          () => tap.idleAfterComplete(sid),
          'the voice turn to settle',
        );

        // A turn held in a tool call, then a second voice turn on the same
        // chat: Hermes answers with its busy-input mode.
        final held = await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Hold this turn.',
        });
        expect(held['status'], 'streaming');
        await tap.until(
          () => tap.types(sid).contains('tool.start'),
          'the held turn to reach its tool',
        );
        final running = await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Say hello once more.',
          'voice_turn': true,
        });
        // ignore: avoid_print
        print('VOICE-CHECK running chat: status=${running['status']}');
        expect(
          running['status'],
          anyOf('queued', 'steered', 'redirected'),
          reason: 'the app reports each of these and never sends queued itself',
        );
        expect(running, isNot(contains('voice_stopped')));
        await tap.rpc.request('session.interrupt', {'session_id': sid});
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }, skip: skip);

  group('a throwaway profile on a scripted model (no paid model call)', () {
    final profile = 'contract-check-${DateTime.now().millisecondsSinceEpoch}';
    late Directory scratch;
    late HttpServer model;

    setUpAll(() async {
      if (url == null) return;
      scratch = await Directory.systemTemp.createTemp('hermes-contract-');
      model = await _serveScriptedModel(
        command: 'rm -rf ${scratch.path}/doomed',
      );
      await client.raw.createProfileEndpointApiProfilesPost(
        profileCreate: ProfileCreate(name: profile, noSkills: true),
      );
      await client.raw.updateConfigRawApiConfigRawPut(
        profile: profile,
        rawConfigUpdate: RawConfigUpdate(
          yamlText:
              '''
model:
  default: "scripted"
  provider: "custom"
  base_url: "http://127.0.0.1:${model.port}/v1"
  api_key: "scripted"
  context_length: 131072
approvals:
  mode: manual
''',
        ),
      );
    });

    tearDownAll(() async {
      if (url == null) return;
      await client.raw.deleteProfileEndpointApiProfilesNameDelete(
        name: profile,
      );
      await model.close(force: true);
      await scratch.delete(recursive: true);
    });

    HermesGatewayTransport connect() {
      final transport = HermesGatewayTransport(
        connect: hermesGatewayConnect(
          baseUrl: url!,
          authRequired: false,
          api: client,
        ),
      );
      addTearDown(transport.close);
      return transport;
    }

    test(
      'a hermes_app chat sent with no folder stores the folder it ran in, '
      'and moving the stored chat shows in its row',
      () async {
        final transport = connect();
        final rpc = GatewayRpcClient(
          await hermesGatewayConnect(
            baseUrl: url!,
            authRequired: false,
            api: client,
          )(),
        );
        addTearDown(rpc.close);
        final workspaces = HermesWorkspacesRepository(
          client.raw,
          rpc.requestWithin,
        );

        final events = await transport
            .send(profile: profile, text: 'Say hello.')
            .toList();
        expect((events.last as ReplyCompleted).failed, isFalse);
        final id = events.whereType<ThreadBound>().single.threadId;
        final bound = events.whereType<WorkspaceBound>().single;

        // The catalog's default_cwd is where the profile's chats run. For a
        // named profile that is its own folder, while fs/default-cwd (the
        // Files page's start for a chat without a stored folder) answers the
        // dashboard's launch folder: a gap noted in the change's design.
        final catalog = await workspaces.catalog(
          profile: resolvedProfile(profile),
        );
        expect(
          catalog,
          isA<WorkspacesOk<WorkspaceCatalog>>(),
          reason: '$catalog',
        );
        final defaultCwd =
            (catalog as WorkspacesOk<WorkspaceCatalog>).value.defaultCwd;
        final stored = await workspaces.sessionFolder(
          id,
          profile: resolvedProfile(profile),
        );
        expect(stored, isA<WorkspacesOk<SessionFolder>>(), reason: '$stored');
        final folder = (stored as WorkspacesOk<SessionFolder>).value;
        expect(folder.cwd, isNotNull);
        expect(folder.cwd, endsWith('/profiles/$profile'));
        final launch =
            ((await client.raw.fsDefaultCwdApiFsDefaultCwdGet(profile: profile))
                    .data!
                as Map)['cwd'];
        expect(launch, isA<String>());
        expect(launch, isNot(folder.cwd), reason: 'fs/default-cwd ignores it');
        expect(folder.cwd, bound.cwd);
        expect(
          folder.cwd,
          defaultCwd,
          reason: 'the folder the profile runs in',
        );

        final target = Directory('${scratch.path}/moved')..createSync();
        final resolved = target.resolveSymbolicLinksSync();
        final moved = await workspaces.moveWorkspace(
          id,
          resolved,
          profile: resolvedProfile(profile),
        );
        expect(moved, isA<WorkspacesOk<MovedWorkspace>>(), reason: '$moved');
        final after = await workspaces.sessionFolder(
          id,
          profile: resolvedProfile(profile),
        );
        expect(after, isA<WorkspacesOk<SessionFolder>>(), reason: '$after');
        expect((after as WorkspacesOk<SessionFolder>).value.cwd, resolved);
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );

    test(
      'an approval offers choices the card can show, and Allow once runs '
      'the command',
      () async {
        final doomed = Directory('${scratch.path}/doomed')..createSync();
        final transport = connect();
        final asked = <ApprovalRequest>[];
        final accepted = <bool>[];

        final events = await transport
            .send(profile: profile, text: 'Clean up.')
            .asyncMap((event) async {
              if (event is ApprovalRequested) {
                asked.add(event.request);
                accepted.add(
                  await transport.answerApproval(
                    event.request.requestId,
                    'once',
                  ),
                );
              }
              return event;
            })
            .toList();

        final request = asked.single;
        expect(request.command, contains('rm -rf'));
        expect(request.choices, containsAll(['once', 'deny']));
        expect(
          request.choices,
          everyElement(isIn(['once', 'session', 'always', 'deny'])),
        );
        expect(accepted, [isTrue]);
        expect((events.last as ReplyCompleted).failed, isFalse);
        expect(doomed.existsSync(), isFalse);
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );

    Future<_GatewayTap> openTap() async {
      final tap = _GatewayTap(
        GatewayRpcClient(
          await hermesGatewayConnect(
            baseUrl: url!,
            authRequired: false,
            api: client,
          )(),
        ),
      );
      addTearDown(tap.close);
      return tap;
    }

    Matcher rpcError(int code) =>
        throwsA(isA<GatewayRpcException>().having((e) => e.code, 'code', code));

    test(
      'a delegation lists two running agents the app parses, which can be '
      'read, steered and stopped, and which only the attached connection '
      'controls',
      () async {
        final tap = await openTap();
        final session = await tap.rpc.request('session.create', {
          'profile': profile,
          'source': 'hermes_app',
        });
        final sid = session['session_id'] as String;
        await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Delegate the crate counting.',
        });
        await tap.until(
          () =>
              tap
                  .eventsOf(sid)
                  .where((e) => e.type == 'subagent.tool')
                  .length >=
              2,
          'two subagent.tool frames',
        );
        final ids = <String>{
          for (final e in tap.eventsOf(sid))
            if (e.type == 'subagent.start') e.payload['subagent_id']! as String,
        };
        expect(ids, hasLength(2));
        // A failed assertion must not leave the children sleeping.
        addTearDown(() async {
          for (final id in ids) {
            try {
              await tap.rpc.request('subagent.interrupt', {
                'session_id': sid,
                'subagent_id': id,
              });
            } on Object {
              // Already ended or the connection is gone.
            }
          }
        });
        Future<Map<String, Object?>> call(
          String method, [
          Map<String, Object?>? p,
        ]) => tap.rpc.request(method, {'session_id': sid, ...?p});

        // subagent.list: both children, running, steerable.
        final list = parseAgentList(await call('subagent.list'))!;
        expect(list.agents.map((a) => a.id).toSet(), ids);
        expect(list.delegations, isEmpty);
        for (final agent in list.agents) {
          expect(agent.state, AgentState.running);
          expect(agent.acceptingSteer, isTrue);
          expect(agent.goal, startsWith('Count the '));
          expect(agent.toolCount, 1);
          expect(agent.lastTool, 'terminal');
          expect(agent.startedAt, isNotNull);
          expect(agent.delegationId, isNotNull);
        }
        final [first, second] = ids.toList();

        // subagent.tail: the child's transcript, with its tool line.
        final tail = parseAgentTail(
          await call('subagent.tail', {'subagent_id': first}),
        )!;
        expect(tail.available, isTrue);
        expect(tail.truncated, isFalse);
        expect(tail.text, contains('terminal(sleep 30)'));

        // subagent.steer: queued for a running child, rejected for an
        // unknown one, and the two request errors.
        expect(
          parseSteerOutcome(
            await call('subagent.steer', {
              'subagent_id': first,
              'text': 'Use the small crate.',
            }),
          ),
          SteerOutcome.queued,
        );
        expect(
          parseSteerOutcome(
            await call('subagent.steer', {
              'subagent_id': 'sa-9-unknown',
              'text': 'Hello',
            }),
          ),
          SteerOutcome.rejected,
        );
        await expectLater(
          call('subagent.steer', {'subagent_id': first, 'text': '  '}),
          rpcError(4002),
        );
        await expectLater(
          call('subagent.steer', {'text': 'x'}),
          rpcError(4000),
        );
        await expectLater(call('subagent.tail'), rpcError(4000));

        // A connection that never resumed the chat: reads and interrupts are
        // 4001, a note is rejected (not 4001).
        final other = await openTap();
        await expectLater(
          other.rpc.request('subagent.list', {'session_id': sid}),
          rpcError(4001),
        );
        await expectLater(
          other.rpc.request('subagent.tail', {
            'session_id': sid,
            'subagent_id': first,
          }),
          rpcError(4001),
        );
        await expectLater(
          other.rpc.request('subagent.interrupt', {
            'session_id': sid,
            'subagent_id': first,
          }),
          rpcError(4001),
        );
        expect(
          parseSteerOutcome(
            await other.rpc.request('subagent.steer', {
              'session_id': sid,
              'subagent_id': first,
              'text': 'x',
            }),
          ),
          SteerOutcome.rejected,
        );

        // subagent.interrupt: found for a running child, not for an unknown
        // one; the child then completes as interrupted and is gone.
        expect(
          parseStopOutcome(
            await call('subagent.interrupt', {'subagent_id': second}),
          ),
          StopOutcome.stopped,
        );
        expect(
          parseStopOutcome(
            await call('subagent.interrupt', {'subagent_id': 'sa-9-unknown'}),
          ),
          StopOutcome.alreadyEnded,
        );
        await tap.until(
          () => tap
              .eventsOf(sid)
              .any(
                (e) =>
                    e.type == 'subagent.complete' &&
                    e.payload['subagent_id'] == second,
              ),
          'the interrupted child to complete',
        );
        final complete = tap
            .eventsOf(sid)
            .firstWhere(
              (e) =>
                  e.type == 'subagent.complete' &&
                  e.payload['subagent_id'] == second,
            );
        expect(complete.payload['status'], 'interrupted');
        // The record is dropped when the child ends; allow a short race.
        var endedTail = parseAgentTail(
          await call('subagent.tail', {'subagent_id': second}),
        )!;
        for (var i = 0; i < 50 && endedTail.available; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          endedTail = parseAgentTail(
            await call('subagent.tail', {'subagent_id': second}),
          )!;
        }
        expect(endedTail.available, isFalse);
        expect(
          parseStopOutcome(
            await call('subagent.interrupt', {'subagent_id': second}),
          ),
          StopOutcome.alreadyEnded,
        );
        expect(
          parseSteerOutcome(
            await call('subagent.steer', {
              'subagent_id': second,
              'text': 'late',
            }),
          ),
          SteerOutcome.rejected,
        );

        // Stop the other child too, so nothing runs on after the test, and
        // see the interrupted delegations listed once they are recorded.
        expect(
          parseStopOutcome(
            await call('subagent.interrupt', {'subagent_id': first}),
          ),
          StopOutcome.stopped,
        );
        AgentList? after;
        for (var i = 0; i < 100; i++) {
          after = parseAgentList(await call('subagent.list'));
          if (after!.agents.isEmpty && after.delegations.length == 2) break;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(after!.agents, isEmpty);
        expect(after.delegations, hasLength(2));
        for (final row in after.delegations) {
          expect(row.state, AgentState.stopped);
          expect(row.goal, startsWith('Count the '));
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );

    test(
      'a background program is listed, stopped once, and reads as stopped '
      'afterwards (a program of the test itself; process.stop is never sent)',
      () async {
        final tap = await openTap();
        final session = await tap.rpc.request('session.create', {
          'profile': profile,
          'source': 'hermes_app',
        });
        final sid = session['session_id'] as String;
        await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Run background server.',
        });
        await tap.until(
          () => tap.eventsOf(sid).any((e) => e.type == 'message.complete'),
          'the reply',
        );
        Future<Map<String, Object?>> call(
          String method, [
          Map<String, Object?>? p,
        ]) => tap.rpc.request(method, {'session_id': sid, ...?p});

        // The program's output is read by a background thread: on a slow
        // machine the first list can precede it. Wait, bounded, for it.
        var running = parseProcessList(await call('process.list'))!;
        for (var i = 0; i < 150; i++) {
          final tail = running.processes.isEmpty
              ? null
              : running.processes.first.outputTail;
          if (tail != null && tail.contains('ready on demo port')) break;
          await Future<void>.delayed(const Duration(milliseconds: 100));
          running = parseProcessList(await call('process.list'))!;
        }
        final row = running.processes.single;
        expect(row.status, ProgramStatus.running);
        expect(row.command, 'echo ready on demo port; sleep 300');
        expect(row.outputTail, contains('ready on demo port'));
        expect(row.exitCode, isNull);
        expect(row.uptime, isNotNull);
        addTearDown(() async {
          try {
            await tap.rpc.request('process.kill', {
              'session_id': sid,
              'process_id': row.id,
            });
          } on Object {
            // Already stopped or the connection is gone.
          }
        });
        // No attachment check: a connection that never resumed the chat reads
        // the same list (design.md; the app still reads only while attached).
        final reader = await openTap();
        expect(
          parseProcessList(
            await reader.rpc.request('process.list', {'session_id': sid}),
          )!.processes.single.id,
          row.id,
        );

        final killed = parseProcessKill(
          await call('process.kill', {'process_id': row.id}),
        )!;
        expect(killed.outcome, KillOutcome.killed);
        expect(killed.completionReason, 'killed');
        expect(killed.output, contains('ready on demo port'));

        final after = parseProcessList(await call('process.list'))!;
        final ended = after.processes.single;
        expect(ended.id, row.id);
        expect(ended.running, isFalse);
        expect(ended.completionReason, 'killed');
        expect(ended.exitCode, isNegative);
        expect(ended.status, ProgramStatus.stopped);

        final again = parseProcessKill(
          await call('process.kill', {'process_id': row.id}),
        )!;
        expect(again.outcome, KillOutcome.alreadyExited);
        expect(again.completionReason, 'killed');
        expect(again.exitCode, isNegative);

        await expectLater(
          call('process.kill', {'process_id': 'proc_000000000000'}),
          rpcError(4044),
        );
        await expectLater(call('process.kill'), rpcError(4012));
        await expectLater(call('process.nope'), rpcError(-32601));
        await expectLater(
          tap.rpc.request('process.list', {'session_id': 'not-a-session'}),
          rpcError(4001),
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );

    test(
      'process.list and process.kill answer 5032 at once when the chat\'s '
      'agent could not be built',
      () async {
        final broken = '$profile-broken';
        await client.raw.createProfileEndpointApiProfilesPost(
          profileCreate: ProfileCreate(name: broken, noSkills: true),
        );
        addTearDown(
          () => client.raw.deleteProfileEndpointApiProfilesNameDelete(
            name: broken,
          ),
        );
        await client.raw.updateConfigRawApiConfigRawPut(
          profile: broken,
          rawConfigUpdate: RawConfigUpdate(
            yamlText:
                'model:\n  default: "none"\n  provider: "no-such-provider"\n',
          ),
        );
        final tap = await openTap();
        final session = await tap.rpc.request('session.create', {
          'profile': broken,
          'source': 'hermes_app',
        });
        final sid = session['session_id'] as String;
        final clock = Stopwatch()..start();
        await expectLater(
          tap.rpc.request('process.list', {'session_id': sid}),
          rpcError(5032),
        );
        expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
        await expectLater(
          tap.rpc.request('process.kill', {
            'session_id': sid,
            'process_id': 'proc_000000000000',
          }),
          rpcError(5032),
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );

    test(
      'an approval is found by its chat on another connection and answered '
      'there by its id, without resuming the chat',
      () async {
        final doomed = Directory('${scratch.path}/doomed')..createSync();
        final transport = connect();
        final other = connect();
        String? threadId;
        final found = <ApprovalRequest>[];
        final accepted = <bool>[];

        final events = await transport
            .send(profile: profile, text: 'Clean up.')
            .asyncMap((event) async {
              if (event is ThreadBound) threadId = event.threadId;
              if (event is ApprovalRequested) {
                found.addAll(
                  await other.pendingApprovals(
                    threadId: threadId!,
                    profile: profile,
                  ),
                );
                accepted.add(
                  await other.answerOpenRequest(
                    event.request.requestId,
                    const ApprovalChoiceAnswer('once'),
                    threadId: threadId,
                    profile: profile,
                  ),
                );
              }
              return event;
            })
            .toList();

        expect(found.single.command, contains('rm -rf'));
        expect(found.single.choices, containsAll(['once', 'deny']));
        expect(accepted, [isTrue]);
        expect((events.last as ReplyCompleted).failed, isFalse);
        expect(doomed.existsSync(), isFalse);
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );

    test(
      'a session made in a second profile is listed and resumed only '
      'there',
      () async {
        final active = (await HermesProfilesRepository(
          client.raw,
        ).loadActive()).active;
        final repository = HermesChatRepository(client.raw);
        final transport = connect();

        final first = await transport
            .send(profile: profile, text: 'Say hello.')
            .toList();
        final bound = first.first as ThreadBound;
        expect((first.last as ReplyCompleted).failed, isFalse);

        expect(
          (await repository.loadThreads(profile: profile)).map((t) => t.id),
          contains(bound.threadId),
        );
        expect(
          (await repository.loadThreads(profile: active)).map((t) => t.id),
          isNot(contains(bound.threadId)),
        );

        final second = await transport
            .send(threadId: bound.threadId, profile: profile, text: 'Again.')
            .toList();
        expect(second.whereType<ThreadBound>(), isEmpty);
        expect((second.last as ReplyCompleted).failed, isFalse);
        expect(
          await repository.loadMessages(bound.threadId, profile: profile),
          hasLength(4),
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );

    test(
      'a chat branches from an earlier reply into a new chat without the '
      'turns after it, and keeps its own',
      () async {
        final repository = HermesChatRepository(client.raw);
        final transport = connect();
        List<String> prompts(List<ChatMessage> messages) => [
          for (final m in messages)
            if (m.role == ChatRole.user) m.content,
        ];

        final first = await transport
            .send(profile: profile, text: 'First question.')
            .toList();
        final parent = (first.first as ThreadBound).threadId;
        addTearDown(() => repository.deleteThread(parent, profile: profile));
        await transport
            .send(threadId: parent, profile: profile, text: 'Second question.')
            .drain<void>();

        final branch = await transport.branchThread(
          parent,
          profile: profile,
          dropTurns: 1,
        );
        expect(branch, isNotNull);
        addTearDown(
          () => repository.deleteThread(branch!.id, profile: profile),
        );

        expect(branch!.id, isNot(parent));
        expect(
          prompts(await repository.loadMessages(branch.id, profile: profile)),
          ['First question.'],
        );
        expect(
          prompts(await repository.loadMessages(parent, profile: profile)),
          ['First question.', 'Second question.'],
        );

        final whole = await transport.branchThread(parent, profile: profile);
        addTearDown(() => repository.deleteThread(whole!.id, profile: profile));
        expect(
          prompts(await repository.loadMessages(whole!.id, profile: profile)),
          ['First question.', 'Second question.'],
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );

    test(
      'checkpoints and the context breakdown answer in the shapes the app '
      'reads (reads only: nothing is restored or compressed)',
      () async {
        final repository = HermesChatRepository(client.raw);
        final transport = connect();
        final events = await transport
            .send(profile: profile, text: 'Contract check.')
            .toList();
        final thread = (events.first as ThreadBound).threadId;
        addTearDown(() => repository.deleteThread(thread, profile: profile));
        final binding = transport.ownedSessionFor(thread, profile: profile)!;

        // Checkpoints are off unless the backend turned them on; an old
        // backend has no `rollback.*`. Neither is a failure.
        final list = await transport.listCheckpoints(binding);
        expect(list, isNot(isA<CheckpointsFailed>()));
        if (list is CheckpointsOn && list.checkpoints.isNotEmpty) {
          expect(list.checkpoints.first.hash, hasLength(greaterThan(6)));
          expect(
            await transport.checkpointChanges(
              binding,
              list.checkpoints.first.hash,
            ),
            isNot(isA<ChangesFailed>()),
          );
        }

        final breakdown = await transport.contextBreakdown(binding);
        expect(breakdown, isNot(isA<BreakdownFailed>()));
        if (breakdown is Breakdown) {
          final percent = breakdown.percent;
          if (percent != null) expect(percent, inInclusiveRange(0, 100));
          expect(
            breakdown.categories.map((c) => c.tokens),
            orderedEquals(
              breakdown.categories.map((c) => c.tokens).toList()
                ..sort((a, b) => b.compareTo(a)),
            ),
          );
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: skip,
    );
  });

  // The checkpoint and context tests run a scripted model on the default
  // profile: Hermes writes a chat's checkpoints into the HERMES_HOME of the
  // profile it runs in but `rollback.*` reads the server's own, so a chat of
  // another profile lists none (found at this backend revision). The
  // `file checkpoints` tests need a backend started with
  // `HERMES_TUI_CHECKPOINTS=1` and `HERMES_DEV_CHECKPOINTS=1` here; without it
  // the `checkpoints off` test runs instead. Run them against a fresh backend.
  final checkpointsOn = Platform.environment['HERMES_DEV_CHECKPOINTS'] == '1';
  final onSkip =
      skip ??
      (checkpointsOn
          ? null
          : 'set HERMES_DEV_CHECKPOINTS=1 and start the backend with '
                'HERMES_TUI_CHECKPOINTS=1');
  final offSkip =
      skip ?? (checkpointsOn ? 'checkpoints are on in this backend' : null);
  final devHome = Platform.environment['HERMES_DEV_HOME'];

  group('file checkpoints and context on a scripted model (no paid model call)', () {
    late HttpServer model;
    late String originalYaml;
    final control = _ScriptControl();
    final longNote = [
      for (var i = 0; i < 400; i++) 'line $i of the long invented note',
    ].join('\n');
    final recorded = <String, Object?>{};

    late _GatewayTap tap;
    late Directory scratch;
    late String sid;

    /// The scripted model for the default profile, plus [extra] config.
    Future<void> setConfig(String extra) =>
        client.raw.updateConfigRawApiConfigRawPut(
          rawConfigUpdate: RawConfigUpdate(
            yamlText:
                '''
model:
  default: "scripted"
  provider: "custom"
  base_url: "http://127.0.0.1:${model.port}/v1"
  api_key: "scripted"
  context_length: 131072
$extra''',
          ),
        );

    /// A throwaway project folder the chats work in.
    Future<Directory> makeScratch() async {
      final made = await Directory.systemTemp.createTemp('hermes-ckpt-');
      addTearDown(() => made.delete(recursive: true));
      final dir = Directory(made.resolveSymbolicLinksSync());
      File('${dir.path}/package.json').writeAsStringSync('{}');
      File('${dir.path}/notes.md')
          .writeAsStringSync('# Plan\nWater the beans\n');
      File('${dir.path}/garden.txt').writeAsStringSync('tomatoes: 4\n');
      return dir;
    }

    Future<String> open({String? cwd}) async {
      final created = await tap.rpc.request('session.create', {
        'profile': 'default',
        'source': 'hermes_app',
        'cwd': cwd ?? scratch.path,
        'cwd_explicit': true,
      });
      final id = created['session_id'] as String;
      addTearDown(
        () => tap.rpc
            .request('session.close', {'session_id': id})
            .then((_) {}, onError: (Object _) {}),
      );
      return id;
    }

    setUpAll(() async {
      if (url == null) return;
      model = await _serveScriptedModel(
        control: control,
        scripts: {
          'Edit one': [
            [
              {
                'name': 'read_file',
                'args': {'path': 'notes.md'},
              },
            ],
            [
              {
                'name': 'patch',
                'args': {
                  'path': 'notes.md',
                  'old_string': 'Water the beans',
                  'new_string': 'Water the beans twice\nPlant the onions',
                },
              },
            ],
          ],
          'Edit two': [
            [
              {
                'name': 'patch',
                'args': {
                  'path': 'notes.md',
                  'old_string': 'Plant the onions',
                  'new_string': 'Plant the leeks',
                },
              },
            ],
            [
              {
                'name': 'write_file',
                'args': {'path': 'long.md', 'content': longNote},
              },
            ],
          ],
          'Many reads': [
            for (var step = 0; step < 4; step++)
              [
                for (var i = 0; i < 3; i++)
                  {
                    'name': 'read_file',
                    'args': {
                      'path': 'notes.md',
                      'offset': step * 3 + i + 1,
                      'limit': 1,
                    },
                  },
              ],
          ],
          'Edit slow': [
            [
              {
                'name': 'terminal',
                'args': {'command': 'sleep 6'},
              },
            ],
          ],
        },
      );
      originalYaml =
          ((await client.raw.getConfigRawApiConfigRawGet()).data!
                  as Map)['yaml']
              as String;
      await setConfig('');
    });

    tearDownAll(() async {
      if (url == null) return;
      final dir = Platform.environment['HERMES_DEV_RECORD'];
      if (dir != null) {
        File('$dir/recorded-${checkpointsOn ? 'on' : 'off'}.json')
            .writeAsStringSync(
              const JsonEncoder.withIndent('  ').convert(recorded),
            );
      }
      // A fresh home's config is only comments, which the dashboard refuses
      // to save back; an empty mapping is the same configuration.
      final hadSettings = originalYaml
          .split('\n')
          .any((l) => l.trim().isNotEmpty && !l.trimLeft().startsWith('#'));
      await client.raw.updateConfigRawApiConfigRawPut(
        rawConfigUpdate: RawConfigUpdate(
          yamlText: hadSettings ? originalYaml : '{}\n',
        ),
      );
      await model.close(force: true);
    });

    setUp(() async {
      if (url == null) return;
      tap = _GatewayTap(
        GatewayRpcClient(
          await hermesGatewayConnect(
            baseUrl: url,
            authRequired: false,
            api: client,
          )(),
        ),
      );
      addTearDown(tap.close);
      scratch = await makeScratch();
      control
        ..failSummaries = false
        ..failStatus = HttpStatus.internalServerError
        ..summaryDelay = Duration.zero
        ..summary = 'Earlier turns: files were written and answered.'
        ..sideCalls.clear();
      sid = await open();
    });

    int completed(String id) =>
        tap.eventsOf(id).where((e) => e.type == 'message.complete').length;

    Future<void> turn(String text, {String? on}) async {
      final id = on ?? sid;
      final before = completed(id);
      await tap.rpc.request('prompt.submit', {'session_id': id, 'text': text});
      await tap.until(
        () => completed(id) > before && tap.idleAfterComplete(id),
        'the turn "$text" to finish',
      );
    }

    /// The raw answer of [method], or `{'error': {code, message}}`, kept under
    /// [rec] for the fixtures when `HERMES_DEV_RECORD` is set.
    Future<Map<String, Object?>> ask(
      String method, {
      Map<String, Object?> params = const {},
      String? on,
      String? rec,
    }) async {
      Map<String, Object?> out;
      try {
        out = {
          'result': await tap.rpc.request(method, {
            'session_id': on ?? sid,
            'profile': 'default',
            ...params,
          }),
        };
      } on GatewayRpcException catch (e) {
        out = {
          'error': {'code': e.code, 'message': e.message},
        };
      }
      if (rec != null) recorded[rec] = out;
      return out;
    }

    Map<String, Object?> ok(Map<String, Object?> answer) {
      expect(answer, contains('result'), reason: '$answer');
      return (answer['result']! as Map).cast<String, Object?>();
    }

    ({int code, String message}) refused(Map<String, Object?> answer) {
      expect(answer, contains('error'), reason: '$answer');
      final error = (answer['error']! as Map).cast<String, Object?>();
      return (
        code: error['code']! as int,
        message: error['message']! as String,
      );
    }

    Future<List<Map<String, Object?>>> rows({String? on, String? rec}) async {
      final list = ok(await ask('rollback.list', on: on, rec: rec));
      expect(list['enabled'], isTrue);
      return [
        for (final row in list['checkpoints']! as List)
          (row as Map).cast<String, Object?>(),
      ];
    }

    test('a folder that was never checkpointed has nothing to list, diff or '
        'restore', () async {
      final bare = await makeScratch();
      final id = await open(cwd: bare.path);
      expect(await rows(on: id, rec: 'list_empty'), isEmpty);

      final diff = ok(
        await ask(
          'rollback.diff',
          params: {'hash': 'abc12345'},
          on: id,
          rec: 'diff_empty_failure',
        ),
      );
      expect(diff['stat'], '');
      expect(diff['diff'], '');

      // The very first checkpoint of a backend creates the store; before
      // it every restore says so, after it an unknown hash is "not found".
      final storeMade =
          devHome != null &&
          File('$devHome/checkpoints/store/HEAD').existsSync();
      for (final params in [
        {'hash': 'abc12345'},
        {'hash': 'abc12345', 'file_path': 'notes.md'},
      ]) {
        final answer = ok(
          await ask(
            'rollback.restore',
            params: params,
            on: id,
            rec: params.length == 1 ? 'restore_bare_full' : 'restore_bare_file',
          ),
        );
        expect(answer['success'], isFalse);
        expect(
          answer['error'],
          devHome != null && !storeMade
              ? 'No checkpoints exist for this directory'
              : anyOf(
                  'No checkpoints exist for this directory',
                  "Checkpoint 'abc12345' not found",
                ),
        );
      }
    }, skip: onSkip);

    test(
      'two edit turns leave checkpoints at each model step, newest first, '
      'and a diff reads against the working tree',
      () async {
        await turn('Edit one');
        final one = await rows(rec: 'list_one');
        expect(one, hasLength(1));
        expect(
          one.single.keys,
          unorderedEquals(['hash', 'timestamp', 'message']),
        );
        expect(one.single['hash'], matches(RegExp(r'^[0-9a-f]{40}$')));
        expect(one.single['message'], 'before patch');
        expect(
          DateTime.tryParse(one.single['timestamp']! as String),
          isNotNull,
        );

        final small = ok(
          await ask(
            'rollback.diff',
            params: {'hash': one.single['hash']},
            rec: 'diff_normal',
          ),
        );
        expect(small.keys, containsAll(['stat', 'diff']));
        expect(small['stat'], contains('notes.md'));
        expect(small['stat'], contains('1 file changed'));
        expect(small['diff'] as String, startsWith('diff --git a/notes.md'));
        expect((small['diff'] as String).length, lessThan(4000));
        expect(small['rendered'], anyOf(isNull, isA<String>()));

        await turn('Edit two');
        // One checkpoint per model step that writes a file, not per turn: the
        // patch and the later write_file of the second turn each made one.
        final three = await rows(rec: 'list_three');
        expect(three.map((r) => r['message']), [
          'before write_file',
          'before patch',
          'before patch',
        ]);
        expect(three.last['hash'], one.single['hash']);

        final cut = ok(
          await ask(
            'rollback.diff',
            params: {'hash': three.last['hash']},
            rec: 'diff_cut',
          ),
        );
        expect(cut['diff'] as String, hasLength(4000));
        expect(cut['stat'], contains('long.md'));
        expect(cut['stat'], contains('notes.md'));
        expect(cut['stat'], contains('2 files changed'));

        // Only the file the newest checkpoint lacks: long.md, 400 lines.
        final newest = ok(
          await ask('rollback.diff', params: {'hash': three.first['hash']}),
        );
        expect(newest['stat'], isNot(contains('notes.md')));
        expect(newest['stat'], contains('1 file changed, 400 insertions(+)'));

        // A 1-based index is read as a position in the list.
        final byIndex = ok(await ask('rollback.diff', params: {'hash': '1'}));
        expect(byIndex['diff'], newest['diff']);
        final tooFar = refused(
          await ask(
            'rollback.diff',
            params: {'hash': '9'},
            rec: 'diff_bad_index',
          ),
        );
        expect(tooFar.code, 5022);
        expect(tooFar.message, 'Invalid checkpoint number. Use 1-3.');

        // The engine swallows a bad hash into an empty diff.
        final bad = ok(
          await ask('rollback.diff', params: {'hash': 'deadbeefdeadbeef'}),
        );
        expect(bad, {'stat': '', 'diff': ''});
        expect(refused(await ask('rollback.diff', rec: 'diff_hash_required')), (
          code: 4014,
          message: 'hash required',
        ));

        // The list belongs to the folder: a second chat in it sees it all.
        final other = await open();
        expect(
          (await rows(on: other)).map((r) => r['hash']),
          three.map((r) => r['hash']),
        );
      },
      skip: onSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'restoring one file brings it back, leaves the chat alone and saves '
      'the state it replaced',
      () async {
        await turn('Edit one');
        await turn('Edit two');
        final before = await rows();
        final oldest = before.last['hash']! as String;
        final historyBefore = ok(await ask('session.history'))['count'];

        final restored = ok(
          await ask(
            'rollback.restore',
            params: {'hash': oldest, 'file_path': 'notes.md'},
            rec: 'restore_file',
          ),
        );
        expect(restored['success'], isTrue);
        expect(restored['restored_to'], oldest.substring(0, 8));
        expect(restored['reason'], 'before patch');
        expect(restored['file'], 'notes.md');
        expect(restored['directory'], scratch.path);
        expect(restored, isNot(contains('history_removed')));
        expect(
          File('${scratch.path}/notes.md').readAsStringSync(),
          '# Plan\nWater the beans\n',
        );
        expect(File('${scratch.path}/long.md').existsSync(), isTrue);
        expect(ok(await ask('session.history'))['count'], historyBefore);

        final after = await rows(rec: 'list_after_restore');
        expect(after, hasLength(before.length + 1));
        expect(
          after.first['message'],
          'pre-rollback snapshot (restoring to ${oldest.substring(0, 8)})',
        );
        expect(
          after.skip(1).map((r) => r['hash']),
          before.map((r) => r['hash']),
        );
      },
      skip: onSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'restoring everything also removes the last turn from the chat',
      () async {
        await turn('Edit one');
        await turn('Edit two');
        final oldest = (await rows()).last['hash']! as String;
        final historyBefore = ok(await ask('session.history'))['count'] as int;

        final restored = ok(
          await ask(
            'rollback.restore',
            params: {'hash': oldest},
            rec: 'restore_full',
          ),
        );
        expect(restored['success'], isTrue);
        expect(restored['restored_to'], oldest.substring(0, 8));
        expect(restored['directory'], scratch.path);
        final removed = restored['history_removed'];
        expect(removed, isA<int>());
        expect(removed as int, greaterThan(0));
        expect(
          ok(await ask('session.history'))['count'],
          historyBefore - removed,
        );
        expect(
          File('${scratch.path}/notes.md').readAsStringSync(),
          '# Plan\nWater the beans\n',
        );
        // Files created after the checkpoint stay.
        expect(File('${scratch.path}/long.md').existsSync(), isTrue);
      },
      skip: onSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'a restore that cannot run answers success false with a reason',
      () async {
        await turn('Edit one');
        final hash = (await rows()).single['hash']! as String;

        Future<String> error(Map<String, Object?> params, String rec) async {
          final answer = ok(
            await ask('rollback.restore', params: params, rec: rec),
          );
          expect(answer['success'], isFalse);
          return answer['error']! as String;
        }

        expect(
          await error({'hash': 'deadbeefdeadbeef'}, 'restore_not_found'),
          "Checkpoint 'deadbeefdeadbeef' not found",
        );
        expect(
          await error({
            'hash': hash,
            'file_path': '../x',
          }, 'restore_path_escapes'),
          startsWith('File path escapes the working directory via traversal'),
        );
        expect(
          await error({
            'hash': hash,
            'file_path': '/etc/passwd',
          }, 'restore_absolute_path'),
          startsWith('File path must be relative'),
        );
        // The RPC restores with git checkout, so a name the checkpoint lacks is
        // a git error, not "matched no files".
        expect(
          await error({
            'hash': hash,
            'file_path': 'missing.md',
          }, 'restore_failed'),
          startsWith('Restore failed: error: pathspec'),
        );
        expect(
          refused(await ask('rollback.restore', rec: 'restore_hash_required')),
          (code: 4014, message: 'hash required'),
        );
        expect(
          File('${scratch.path}/notes.md').readAsStringSync(),
          contains('Water the beans twice'),
        );
      },
      skip: onSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'a nested repository is named in the reason, blocks a full restore '
      'and not a one-file restore',
      () async {
        final nested = Directory('${scratch.path}/vendor/lib')
          ..createSync(recursive: true);
        File('${nested.path}/a.txt').writeAsStringSync('x\n');
        for (final args in [
          ['init', '-q'],
          ['add', '.'],
          [
            '-c',
            'user.name=Demo',
            '-c',
            'user.email=demo@example.invalid',
            'commit',
            '-q',
            '-m',
            'init',
          ],
        ]) {
          final run = await Process.run('git', ['-C', nested.path, ...args]);
          expect(run.exitCode, 0, reason: '${run.stderr}');
        }
        await turn('Edit one');
        final list = await rows(rec: 'list_nested');
        expect(
          list.single['message'],
          'before patch [nested git repos not captured: vendor/lib]',
        );
        final hash = list.single['hash']! as String;

        final full = ok(
          await ask(
            'rollback.restore',
            params: {'hash': hash},
            rec: 'restore_nested',
          ),
        );
        expect(full['success'], isFalse);
        expect(
          full['error'],
          'Checkpoint contains nested git repositories that were not '
          'captured (vendor/lib); rollback was not performed',
        );
        expect(full['nested_repositories'], ['vendor/lib']);
        expect(
          File('${scratch.path}/notes.md').readAsStringSync(),
          contains('Water the beans twice'),
        );

        final file = ok(
          await ask(
            'rollback.restore',
            params: {'hash': hash, 'file_path': 'notes.md'},
          ),
        );
        expect(file['success'], isTrue);
      },
      skip: onSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'while a reply runs a full restore and a compress answer 4009, a '
      'one-file restore does not, and the breakdown still reads',
      () async {
        await turn('Edit one');
        final hash = (await rows()).single['hash']! as String;
        await tap.rpc.request('prompt.submit', {
          'session_id': sid,
          'text': 'Edit slow',
        });
        await tap.until(
          () =>
              tap.types(sid).contains('tool.start') &&
              tap
                  .eventsOf(sid)
                  .any(
                    (e) =>
                        e.type == 'tool.start' &&
                        e.payload['name'] == 'terminal',
                  ),
          'the slow command to start',
        );
        final full = refused(
          await ask(
            'rollback.restore',
            params: {'hash': hash},
            rec: 'restore_busy',
          ),
        );
        expect(full.code, 4009);
        expect(full.message, startsWith('session busy'));
        final compress = refused(
          await ask('session.compress', rec: 'compress_busy_replying'),
        );
        expect(compress.code, 4009);
        expect(compress.message, startsWith('session busy'));

        final file = ok(
          await ask(
            'rollback.restore',
            params: {'hash': hash, 'file_path': 'notes.md'},
          ),
        );
        expect(file['success'], isTrue);
        expect(
          ok(await ask('session.context_breakdown')),
          contains('categories'),
        );
        await tap.until(
          () => completed(sid) > 1 && tap.idleAfterComplete(sid),
          'the slow turn to end',
        );
      },
      skip: onSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'with checkpoints off, edits leave nothing and every call says so',
      () async {
        await turn('Edit one');
        final list = ok(await ask('rollback.list', rec: 'list_off'));
        expect(list, {'enabled': false, 'checkpoints': <Object?>[]});
        if (devHome != null) {
          expect(File('$devHome/checkpoints/store/HEAD').existsSync(), isFalse);
        }
        final diff = await ask(
          'rollback.diff',
          params: {'hash': 'abc12345'},
          rec: 'diff_off',
        );
        final restore = await ask(
          'rollback.restore',
          params: {'hash': 'abc12345', 'file_path': 'notes.md'},
          rec: 'restore_off',
        );
        // What the server answers with the feature off, recorded as it is.
        expect(ok(diff), {'stat': '', 'diff': ''});
        expect(ok(restore), {
          'success': false,
          'error': 'No checkpoints exist for this directory',
        });
        expect(
          File('${scratch.path}/notes.md').readAsStringSync(),
          contains('Water the beans twice'),
        );
      },
      skip: offSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'the context breakdown is empty before the agent is built and lists '
      'the categories that hold something afterwards',
      () async {
        final early = ok(
          await ask('session.context_breakdown', rec: 'breakdown_early'),
        );
        expect(early['categories'], isEmpty);
        expect(early['estimated_total'], 0);
        expect(early['context_used'], 0);
        expect(early['context_percent'], 0);

        await turn('Say hi');
        final breakdown = ok(
          await ask('session.context_breakdown', rec: 'breakdown_four'),
        );
        final categories = [
          for (final c in breakdown['categories']! as List)
            (c as Map).cast<String, Object?>(),
        ];
        for (final c in categories) {
          expect(c['id'], isA<String>());
          expect(c['label'], isA<String>());
          expect(c['color'], isA<String>());
          expect(c['tokens'], isA<int>());
        }
        // A bare profile fills four of the eight; the rest are dropped at 0.
        expect(categories.map((c) => c['id']), [
          'system_prompt',
          'tool_definitions',
          'subagent_definitions',
          'conversation',
        ]);
        expect(breakdown['context_max'], 131072);
        expect(breakdown['model'], 'scripted');
        expect(breakdown['context_source'], isA<String>());
        expect(breakdown['context_estimated'], isA<bool>());
        expect(breakdown['estimated_total'], isA<int>());
        expect(breakdown['context_percent'], inInclusiveRange(0, 100));
        expect(breakdown['context_files'], isA<List<Object?>>());
        expect(breakdown['context_files'] as List, isNotEmpty);
        for (final file in breakdown['context_files']! as List) {
          expect(
            (file as Map).keys,
            containsAll([
              'label',
              'path',
              'chars',
              'est_tokens',
              'loaded',
              'status',
            ]),
          );
        }
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'rules, memory and MCP tools add their own categories',
      () async {
        final mcp = await _serveMinimalMcp();
        addTearDown(() => mcp.close(force: true));
        final memories = Directory('$devHome/memories')
          ..createSync(recursive: true);
        final memoryFile = File('${memories.path}/MEMORY.md');
        final original = memoryFile.existsSync()
            ? memoryFile.readAsStringSync()
            : null;
        memoryFile.writeAsStringSync(
          'The demo garden has six tomato plants.\n',
        );
        addTearDown(() {
          if (original == null) {
            memoryFile.deleteSync();
          } else {
            memoryFile.writeAsStringSync(original);
          }
        });
        File('${scratch.path}/AGENTS.md').writeAsStringSync(
          '# Rules\nAlways water the beans before planting the onions.\n',
        );
        addTearDown(() => setConfig(''));
        // Tool search would defer the MCP tools out of the request.
        await setConfig(
          'tools:\n  tool_search:\n    enabled: "off"\n'
          'mcp_servers:\n  contract-check-ctx:\n'
          '    url: "http://127.0.0.1:${mcp.port}/mcp"\n',
        );

        Map<String, Object?>? last;
        final deadline = DateTime.now().add(const Duration(seconds: 40));
        while (DateTime.now().isBefore(deadline)) {
          final id = await open();
          await turn('Say hi', on: id);
          last = ok(
            await ask(
              'session.context_breakdown',
              on: id,
              rec: 'breakdown_seven',
            ),
          );
          final ids = [
            for (final c in last['categories']! as List) (c as Map)['id'],
          ];
          if (ids.contains('mcp')) break;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        final ids = [
          for (final c in last!['categories']! as List) (c as Map)['id'],
        ];
        // The skills index never showed up here (see the task notes).
        expect(
          ids,
          containsAll([
            'system_prompt',
            'tool_definitions',
            'rules',
            'mcp',
            'subagent_definitions',
            'memory',
            'conversation',
          ]),
        );
        final files = [
          for (final f in last['context_files']! as List) (f as Map)['label'],
        ];
        expect(files, contains('AGENTS.md'));
      },
      skip: skip ?? (devHome == null ? 'set HERMES_DEV_HOME' : null),
      timeout: const Timeout(Duration(minutes: 3)),
    );

    group('compress', () {
      Future<String> longChat({int turns = 2, String suffix = ''}) async {
        final id = await open();
        for (var i = 0; i < turns; i++) {
          await turn('Many reads $i$suffix', on: id);
        }
        return id;
      }

      test(
        'too few messages is a no-op, with or without any',
        () async {
          final none = ok(
            await ask('session.compress', rec: 'compress_noop_empty'),
          );
          expect(none['status'], 'compressed');
          expect(none['removed'], 0);
          expect(none['summary'], containsPair('noop', true));
          expect(
            (none['summary']! as Map)['headline'],
            'No changes from compression: 0 messages',
          );
          await turn('Say hi');
          final two = ok(await ask('session.compress', rec: 'compress_noop'));
          expect(two['before_messages'], 2);
          expect(two['after_messages'], 2);
          expect(two['summary'], containsPair('noop', true));
          expect(
            (two['summary']! as Map)['headline'],
            'No changes from compression: 2 messages',
          );
          expect(
            (two['summary']! as Map)['token_line'],
            matches(
              RegExp(r'^Approx request size: ~[\d,]+ tokens \(unchanged\)$'),
            ),
          );
          await turn('Say hi');
          await turn('Say hi');
          final six = ok(await ask('session.compress'));
          expect(six['before_messages'], 6);
          expect(six['summary'], containsPair('noop', true));
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 3)),
      );

      test(
        'a long chat compresses in place: status updates, the summary, a '
        'usage that drops, and the compacted rows kept for include_compacted',
        () async {
          final created = await tap.rpc.request('session.create', {
            'profile': 'default',
            'source': 'hermes_app',
            'cwd': scratch.path,
            'cwd_explicit': true,
          });
          final id = created['session_id'] as String;
          final stored = created['stored_session_id'] as String;
          addTearDown(
            () => tap.rpc
                .request('session.close', {'session_id': id})
                .then((_) {}, onError: (Object _) {}),
          );
          // 91% of the 131,072-token window, as the provider reports it.
          await turn('Many reads 0 [[tokens=120000]]', on: id);
          await turn('Many reads 1 [[tokens=120000]]', on: id);
          final usage = ok(
            await ask('session.usage', on: id, rec: 'usage_high'),
          );
          expect(usage['context_percent'], inInclusiveRange(85, 100));
          expect(usage['context_max'], 131072);
          final pushed = [
            for (final e in tap.eventsOf(id))
              if (e.type == 'session.usage' || e.type == 'message.complete')
                ((e.payload['usage'] as Map?)?['context_percent']),
          ].whereType<int>();
          expect(pushed.any((p) => p >= 85), isTrue);
          final breakdown = ok(
            await ask(
              'session.context_breakdown',
              on: id,
              rec: 'breakdown_high',
            ),
          );
          expect(breakdown['context_percent'], inInclusiveRange(85, 100));
          final historyBefore = ok(
            await ask('session.history', on: id),
          )['count'];
          final statusBefore = tap.eventsOf(id).length;

          final answer = ok(
            await ask(
              'session.compress',
              params: {'focus_topic': 'the garden notes'},
              on: id,
              rec: 'compress_compressed',
            ),
          );
          expect(answer['status'], 'compressed');
          expect(answer['removed'], greaterThan(0));
          expect(answer['before_messages'], historyBefore);
          expect(answer['after_messages'], lessThan(historyBefore as int));
          expect(answer['before_tokens'], isA<int>());
          expect(answer['after_tokens'], isA<int>());
          final summary = (answer['summary']! as Map).cast<String, Object?>();
          expect(summary['noop'], isFalse);
          expect(summary['aborted'], isFalse);
          expect(summary['refused_would_grow'], isFalse);
          expect(summary['fallback_used'], isFalse);
          expect(
            summary['headline'],
            'Compressed: $historyBefore → ${answer['after_messages']} messages',
          );
          expect(
            summary['token_line'],
            matches(RegExp(r'^Approx request size: ~[\d,]+ → ~[\d,]+ tokens$')),
          );
          expect(answer['messages'], isA<List<Object?>>());
          expect(answer['info'], isA<Map<String, Object?>>());
          // A count, not a shape: 0.23 counts the archived rows too.
          expect(
            (answer['usage']! as Map)['compressions'],
            greaterThanOrEqualTo(1),
          );

          // The focus reaches the summarizer, whose instructions carry it.
          expect(
            control.sideSystem.any((s) => s.contains('the garden notes')),
            isTrue,
          );
          // Hermes pins `compressing`, reports its own compaction progress
          // and ends with a plain `status` whose text is `ready`.
          final statuses = [
            for (final e in tap.eventsOf(id).skip(statusBefore))
              if (e.type == 'status.update')
                (kind: e.payload['kind'], text: e.payload['text']),
          ];
          recorded['status_updates'] = [
            for (final s in statuses) {'kind': s.kind, 'text': s.text},
          ];
          expect(statuses.first.kind, 'compressing');
          expect(statuses.last, (kind: 'status', text: 'ready'));
          expect(statuses.map((s) => s.kind), contains('compacted'));

          // Right after, the provider's anchor is gone: no context figure
          // until the next turn, and the breakdown is a local estimate.
          final after = ok(
            await ask('session.usage', on: id, rec: 'usage_after'),
          );
          expect(after, isNot(contains('context_used')));
          // 0.23 counts the archived rows a compaction writes, not runs.
          expect(after['compressions'], greaterThanOrEqualTo(1));
          final local = ok(
            await ask(
              'session.context_breakdown',
              on: id,
              rec: 'breakdown_after',
            ),
          );
          expect(local['context_source'], 'local_estimate');
          expect(local['context_percent'], lessThan(85));

          await turn('Say hi', on: id);
          final next = ok(await ask('session.usage', on: id));
          expect(next['context_percent'], lessThan(85));

          // In place: the same stored chat, its default view the compressed
          // one, the replaced rows only with include_compacted.
          Future<int> count(bool compacted) async {
            final response = await client.raw
                .getSessionMessagesApiSessionsSessionIdMessagesGet(
                  sessionId: stored,
                  includeCompacted: compacted,
                );
            final data = response.data;
            final list = data is Map ? data['messages'] ?? data['items'] : data;
            return (list! as List).length;
          }

          final compressed = await count(false);
          final everything = await count(true);
          expect(compressed, lessThan(everything));
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 4)),
      );

      test(
        'a second compress while one runs answers 4009',
        () async {
          final id = await longChat();
          control.summaryDelay = const Duration(seconds: 4);
          final first = ask('session.compress', on: id);
          await Future<void>.delayed(const Duration(seconds: 1));
          final second = refused(
            await ask(
              'session.compress',
              on: id,
              rec: 'compress_busy_compressing',
            ),
          );
          expect(second.code, 4009);
          expect(second.message, contains('/compress is running'));
          // A prompt sent meanwhile is queued, not refused.
          final prompt = ok(
            await ask(
              'prompt.submit',
              params: {'text': 'Say hi'},
              on: id,
              rec: 'prompt_while_compressing',
            ),
          );
          expect(prompt['status'], 'queued');
          expect(ok(await first)['status'], 'compressed');
          await tap.until(() => tap.idleAfterComplete(id), 'the queued prompt');
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 4)),
      );

      test(
        'a summary that cannot be written aborts, one that is empty aborts, '
        'one that is larger is refused',
        () async {
          var id = await longChat();
          control
            ..failSummaries = true
            ..failStatus = HttpStatus.unauthorized;
          final denied = ok(
            await ask('session.compress', on: id, rec: 'compress_aborted'),
          );
          control.failSummaries = false;
          expect(denied['status'], 'aborted');
          expect(denied['removed'], 0);
          expect(denied['before_messages'], denied['after_messages']);
          expect(denied['summary'], containsPair('aborted', true));
          expect((denied['summary']! as Map)['note'], contains('Reason:'));

          id = await longChat();
          control.summary = '';
          final empty = ok(await ask('session.compress', on: id));
          expect(empty['status'], 'aborted');
          expect(empty['summary'], containsPair('aborted', true));

          id = await longChat();
          control.summary = 'x' * 200000;
          final grown = ok(
            await ask(
              'session.compress',
              on: id,
              rec: 'compress_refused_would_grow',
            ),
          );
          expect(grown['status'], 'compressed');
          expect(grown['removed'], 0);
          expect(grown['summary'], containsPair('refused_would_grow', true));
          expect(grown['summary'], containsPair('noop', true));
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 5)),
      );

      test(
        'a failing summary on a short chat is refused with the fallback '
        'flagged',
        () async {
          final id = await longChat(turns: 1);
          control.failSummaries = true;
          final answer = ok(
            await ask(
              'session.compress',
              on: id,
              rec: 'compress_fallback_refused',
            ),
          );
          expect(answer['status'], 'compressed');
          expect(answer['removed'], 0);
          final summary = (answer['summary']! as Map).cast<String, Object?>();
          expect(summary['refused_would_grow'], isTrue);
          expect(summary['fallback_used'], isTrue);
          expect(summary['note'], contains('Reason:'));
        },
        skip: skip,
        timeout: const Timeout(Duration(minutes: 3)),
      );
    });

    test(
      'the app reads the real answers: list, changes, restore, breakdown and '
      'compress through the gateway transport',
      () async {
        final transport = HermesGatewayTransport(
          connect: hermesGatewayConnect(
            baseUrl: url!,
            authRequired: false,
            api: client,
          ),
        );
        addTearDown(transport.close);
        final workspace = WorkspaceChoice(path: scratch.path);
        Future<String> send(String text, [String? thread]) async {
          final events = await transport
              .send(
                profile: 'default',
                text: text,
                threadId: thread,
                workspace: workspace,
              )
              .toList();
          return thread ?? events.whereType<ThreadBound>().first.threadId;
        }

        final thread = await send('Edit one');
        addTearDown(
          () =>
              HermesChatRepository(client.raw)
                  .deleteThread(thread, profile: 'default'),
        );
        final binding = transport.ownedSessionFor(thread, profile: 'default')!;

        final early = await transport.contextBreakdown(binding);
        expect(early, isA<Breakdown>());
        final breakdown = early as Breakdown;
        expect(breakdown.categories, isNotEmpty);
        expect(breakdown.max, 131072);
        expect(breakdown.model, 'scripted');
        final sizes = breakdown.categories.map((c) => c.tokens).toList();
        expect(
          sizes,
          orderedEquals(<int>[...sizes]..sort((a, b) => b.compareTo(a))),
        );

        if (checkpointsOn) {
          await send('Edit two', thread);
          final list = await transport.listCheckpoints(binding);
          expect(list, isA<CheckpointsOn>());
          final on = list as CheckpointsOn;
          expect(on.checkpoints, hasLength(3));
          expect(on.checkpoints.map((c) => c.reason), [
            CheckpointReason.beforeEdit,
            CheckpointReason.beforeEdit,
            CheckpointReason.beforeEdit,
          ]);
          expect(on.checkpoints.every((c) => c.timestamp != null), isTrue);

          final changes = await transport.checkpointChanges(
            binding,
            on.checkpoints.last.hash,
          );
          expect(changes, isA<Changes>());
          final files = (changes as Changes).files;
          expect(
            files.map((f) => f.path),
            unorderedEquals(['long.md', 'notes.md']),
          );
          expect(changes.truncated, isTrue);
          expect(files.every((f) => f.restorable), isTrue);
          expect(
            files.firstWhere((f) => f.path == 'notes.md').changes,
            isNotNull,
          );

          final one = await transport.restoreCheckpoint(
            thread,
            profile: 'default',
            hash: on.checkpoints.last.hash,
            filePath: 'notes.md',
          );
          expect(one, isA<Restored>());
          expect((one as Restored).historyRemoved, 0);

          final all = await transport.restoreCheckpoint(
            thread,
            profile: 'default',
            hash: on.checkpoints.last.hash,
          );
          expect(all, isA<Restored>());
          expect((all as Restored).historyRemoved, greaterThan(0));

          final snapshots =
              ((await transport.listCheckpoints(binding)) as CheckpointsOn)
                  .checkpoints
                  .where((c) => c.reason == CheckpointReason.beforeRestore)
                  .toList();
          expect(snapshots, isNotEmpty);
          expect(
            snapshots.map((c) => c.restoredFrom),
            everyElement(on.checkpoints.last.hash.substring(0, 8)),
          );
        } else {
          expect(
            await transport.listCheckpoints(binding),
            isA<CheckpointsOff>(),
          );
        }

        await send('Many reads a', thread);
        await send('Many reads b', thread);
        // The reply stream ends on `message.complete`, a moment before Hermes
        // clears the session's `running` flag, and a compress asked inside
        // that gap is answered 4009 (`_manual_compress_turn` refuses while
        // `session["running"]` is set). `session.active_list` reports that
        // same flag as `working` or `idle`; wait until it lists the chat as
        // `idle`. An unlisted chat or a failed call is not idle.
        final settled = DateTime.now().add(const Duration(seconds: 30));
        while (true) {
          final listed = await tap.rpc.request('session.active_list', {});
          String? seen;
          for (final row in listed['sessions']! as List) {
            if (row is Map && row['session_key'] == thread) {
              seen = row['status'] as String?;
            }
          }
          if (seen == 'idle') break;
          if (DateTime.now().isAfter(settled)) {
            fail('the chat was not listed as idle 30 s after its last reply');
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        final compressed = await transport.compressSession(
          thread,
          profile: 'default',
          focus: 'the garden notes',
        );
        expect(compressed, isA<Compressed>());
        expect((compressed as Compressed).beforeMessages, isNotNull);
        expect(compressed.afterMessages, lessThan(compressed.beforeMessages!));
        expect(compressed.fallbackUsed, isFalse);
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 6)),
    );

    // Last: Hermes keeps the terminal backend of the first docker session in
    // its environment for the life of the process, so later chats of this
    // backend would not be checkpointed.
    test(
      'a container backend lists, but refuses a diff with 5022 and a restore '
      'with success false',
      () async {
        await turn('Edit one');
        final hash = (await rows()).single['hash']! as String;
        addTearDown(() => setConfig(''));
        await setConfig('terminal:\n  backend: docker\n');
        final id = await open();
        expect(await rows(on: id), hasLength(greaterThanOrEqualTo(1)));
        const refusal =
            'Checkpoints are not taken for terminal.backend=docker: file '
            'paths belong to the container, not this host.';
        expect(
          refused(
            await ask(
              'rollback.diff',
              params: {'hash': hash},
              on: id,
              rec: 'diff_container',
            ),
          ),
          (code: 5022, message: refusal),
        );
        final restore = ok(
          await ask(
            'rollback.restore',
            params: {'hash': hash},
            on: id,
            rec: 'restore_container',
          ),
        );
        expect(restore, {'success': false, 'error': refusal});
      },
      skip: onSkip,
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });
}

/// Just enough of an OAuth provider for Hermes to start a sign-in against: an
/// MCP endpoint that answers 401 and points at its metadata, the metadata, and
/// dynamic client registration. Nobody can approve at it, and nothing leaves
/// the loopback interface.
Future<HttpServer> _serveMinimalOAuthProvider() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final base = 'http://127.0.0.1:${server.port}';
  server.listen((request) async {
    final path = request.uri.path;
    var status = HttpStatus.notFound;
    Object? body = <String, Object?>{};
    if (path == '/mcp') {
      status = HttpStatus.unauthorized;
      request.response.headers.set(
        'WWW-Authenticate',
        'Bearer resource_metadata="$base/.well-known/oauth-protected-resource"',
      );
    } else if (path.startsWith('/.well-known/oauth-protected-resource')) {
      status = HttpStatus.ok;
      body = {
        'resource': '$base/mcp',
        'authorization_servers': [base],
      };
    } else if (path.startsWith('/.well-known/oauth-authorization-server') ||
        path.startsWith('/.well-known/openid-configuration')) {
      status = HttpStatus.ok;
      body = {
        'issuer': base,
        'authorization_endpoint': '$base/authorize',
        'token_endpoint': '$base/token',
        'registration_endpoint': '$base/register',
        'response_types_supported': ['code'],
        'grant_types_supported': ['authorization_code', 'refresh_token'],
        'code_challenge_methods_supported': ['S256'],
        'token_endpoint_auth_methods_supported': ['none'],
      };
    } else if (path == '/register' && request.method == 'POST') {
      final registration = jsonDecode(await utf8.decoder.bind(request).join());
      status = HttpStatus.created;
      body = {
        'client_id': 'contract-check-client',
        'redirect_uris': registration is Map
            ? registration['redirect_uris']
            : [],
        'token_endpoint_auth_method': 'none',
        'grant_types': ['authorization_code', 'refresh_token'],
        'response_types': ['code'],
      };
    }
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await request.response.close();
  });
  return server;
}

/// A minimal MCP server over streamable HTTP with one tool and one prompt, for
/// the dashboard to probe. It answers every request with plain JSON.
Future<HttpServer> _serveMinimalMcp() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    if (request.method != 'POST') {
      request.response.statusCode = HttpStatus.methodNotAllowed;
      await request.response.close();
      return;
    }
    final body = jsonDecode(await utf8.decoder.bind(request).join());
    final method = body is Map ? body['method'] : null;
    final id = body is Map ? body['id'] : null;
    Object? result;
    switch (method) {
      case 'initialize':
        result = {
          'protocolVersion':
              ((body as Map<String, dynamic>)['params']
                  as Map<String, dynamic>?)?['protocolVersion'] ??
              '2025-03-26',
          'capabilities': {'tools': {}, 'prompts': {}, 'resources': {}},
          'serverInfo': {'name': 'contract-check', 'version': '1.0.0'},
        };
      case 'tools/list':
        result = {
          'tools': [
            {
              'name': 'echo',
              'description': 'Echoes its input.',
              'inputSchema': {
                'type': 'object',
                'properties': {
                  'text': {'type': 'string'},
                },
              },
            },
          ],
        };
      case 'prompts/list':
        result = {
          'prompts': [
            {'name': 'greet'},
          ],
        };
      case 'resources/list':
        result = {'resources': <Object?>[]};
      case 'ping':
        result = <String, Object?>{};
    }
    if (id == null) {
      request.response.statusCode = HttpStatus.accepted;
    } else {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': id,
          if (result != null)
            'result': result
          else
            'error': {'code': -32601, 'message': 'Method not found'},
        }),
      );
    }
    await request.response.close();
  });
  return server;
}

/// What a scripted model does next, and what it was asked, for the tests that
/// change it between turns.
class _ScriptControl {
  /// Answer Hermes' own summary calls (no tools) with a server error, so a
  /// compression cannot write its summary.
  bool failSummaries = false;

  /// The HTTP status a failing summary call answers with.
  int failStatus = HttpStatus.internalServerError;

  /// What the model answers a summary call with.
  String summary = 'Earlier turns: files were written and answered.';

  /// How long a summary call waits before it answers.
  Duration summaryDelay = Duration.zero;

  /// The first 200 characters of the last message of each request that
  /// carried no tools, in order.
  final sideCalls = <String>[];

  /// The system message of each side call, where 0.23 keeps the summarizer's
  /// instructions (the focus topic among them).
  final sideSystem = <String>[];
}

/// An OpenAI-compatible model that answers a prompt containing "Clean up"
/// with one terminal call running [command], a prompt containing a key of
/// [scripts] with that key's steps (each a list of tool calls,
/// `{'name': …, 'args': {…}}`, answered one step per model request of the
/// turn), and anything else, including the call's result and Hermes' own
/// side calls, with a plain line. A `[[tokens=N]]` in the newest user message
/// makes the answer report N prompt tokens, which is what Hermes anchors its
/// context meter to.
///
/// Two more prompts script the agent-control checks: "Delegate" answers with
/// a `delegate_task` call holding two goals, and "Run background" with a
/// background `terminal` call (`sleep 300`). A delegated child, told apart by
/// its system prompt ("focused subagent"), runs `terminal` `sleep 30` on its
/// first turn and answers plainly after the tool's result. With [reasoning],
/// every answer to a prompt containing "Think" carries it as the model's
/// `reasoning_content`.
Future<HttpServer> _serveScriptedModel({
  String? command,
  Map<String, List<List<Map<String, Object?>>>> scripts = const {},
  _ScriptControl? control,
  void Function(String? authorization, List<String> tools)? onTurn,
  String? reasoning,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final response = request.response;
    if (request.uri.path.endsWith('/models')) {
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'object': 'list',
          // LM Studio's own listing (`/api/v1/models`) reads `models`.
          'models': [
            {'key': 'scripted', 'type': 'llm'},
          ],
          'data': [
            {'id': 'scripted', 'object': 'model', 'context_length': 131072},
          ],
        }),
      );
      await response.close();
      return;
    }
    // Hermes also probes the endpoint (`/models/<id>`, `/api/show`); only a
    // chat request carries a body.
    final raw = await utf8.decoder.bind(request).join();
    final decoded = raw.startsWith('{') ? jsonDecode(raw) : null;
    if (decoded is! Map<String, dynamic> || decoded['messages'] is! List) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final body = decoded;
    onTurn?.call(request.headers.value('authorization'), [
      for (final tool in (body['tools'] as List?) ?? const [])
        ?((tool as Map)['function'] as Map?)?['name'] as String?,
    ]);
    final messages = (body['messages'] as List).cast<Map<String, dynamic>>();
    final last = messages.last;
    final userTurn = last['role'] == 'user';
    final lastText = jsonEncode(last['content']);
    final isChild = jsonEncode(messages.first['content'])
        .contains('focused subagent');
    final childFirstTurn = isChild && !messages.any((m) => m['role'] == 'tool');
    final canCall = body['tools'] != null;
    final cleanUp =
        command != null && canCall && userTurn && lastText.contains('Clean up');
    final delegate =
        canCall && !isChild && userTurn && lastText.contains('Delegate');
    final background =
        canCall && !isChild && userTurn && lastText.contains('Run background');
    final userAt = messages.lastIndexWhere((m) => m['role'] == 'user');
    final stepsDone = messages
        .skip(userAt + 1)
        .where((m) => m['role'] == 'assistant')
        .length;
    final userText = userAt < 0 ? '' : jsonEncode(messages[userAt]['content']);
    if (!canCall) {
      final head = lastText.length > 200
          ? lastText.substring(0, 200)
          : lastText;
      control?.sideCalls.add(head);
      control?.sideSystem.add(
        messages
            .where((m) => m['role'] == 'system')
            .map((m) => jsonEncode(m['content']))
            .join('\n'),
      );
      if (control != null && control.summaryDelay > Duration.zero) {
        await Future<void>.delayed(control.summaryDelay);
      }
      if (control != null && control.failSummaries) {
        response.statusCode = control.failStatus;
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({
            'error': {'message': 'provider failure'},
          }),
        );
        await response.close();
        return;
      }
    }
    var scripted = <Map<String, Object?>>[];
    if (canCall && !isChild && userAt >= 0) {
      for (final MapEntry(:key, :value) in scripts.entries) {
        if (userText.contains(key) && stepsDone < value.length) {
          scripted = value[stepsDone];
        }
      }
    }
    final callTool =
        cleanUp ||
        delegate ||
        background ||
        (canCall && childFirstTurn) ||
        scripted.isNotEmpty;
    Map<String, Object?> call(String id, String name, Object arguments) => {
      'id': id,
      'type': 'function',
      'function': {'name': name, 'arguments': jsonEncode(arguments)},
    };
    final calls = [
      if (cleanUp) call('call_scripted', 'terminal', {'command': command}),
      if (delegate)
        call('call_delegate', 'delegate_task', {
          'tasks': [
            {'goal': 'Count the apples in the demo crate'},
            {'goal': 'Count the pears in the demo crate'},
          ],
        }),
      if (background)
        call('call_background', 'terminal', {
          'command': 'echo ready on demo port; sleep 300',
          'background': true,
        }),
      if (canCall && childFirstTurn)
        call('call_child', 'terminal', {'command': 'sleep 30'}),
      for (final (i, step) in scripted.indexed)
        call('call_scripted_$i', step['name']! as String, step['args']!),
    ];
    final content = callTool
        ? null
        : body['tools'] == null
        ? control?.summary ?? 'Done.'
        : 'Done.';
    final finish = callTool ? 'tool_calls' : 'stop';
    final thinks = reasoning != null && userText.contains('Think');
    final newestUser = messages.lastWhere(
      (m) => m['role'] == 'user',
      orElse: () => const {},
    );
    final tokens = RegExp(r'\[\[tokens=(\d+)\]\]')
        .firstMatch(jsonEncode(newestUser['content']))
        ?.group(1);
    final promptTokens = tokens == null ? 10 : int.parse(tokens);
    final usage = {
      'prompt_tokens': promptTokens,
      'completion_tokens': 10,
      'total_tokens': promptTokens + 10,
    };
    if (body['stream'] != true) {
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'id': 'chatcmpl-scripted',
          'object': 'chat.completion',
          'model': 'scripted',
          'choices': [
            {
              'index': 0,
              'message': {
                'role': 'assistant',
                'content': content,
                if (thinks) 'reasoning_content': reasoning,
                if (callTool) 'tool_calls': calls,
              },
              'finish_reason': finish,
            },
          ],
          'usage': usage,
        }),
      );
      await response.close();
      return;
    }
    response.headers.contentType = ContentType('text', 'event-stream');
    void chunk(Map<String, Object?> payload) => response.write(
      'data: ${jsonEncode({'id': 'chatcmpl-scripted', 'object': 'chat.completion.chunk', 'model': 'scripted', ...payload})}\n\n',
    );
    chunk({
      'choices': [
        {
          'index': 0,
          'delta': {
            'role': 'assistant',
            'content': content ?? '',
            if (thinks) 'reasoning_content': reasoning,
            if (callTool)
              'tool_calls': [
                for (final (i, call) in calls.indexed) {'index': i, ...call},
              ],
          },
          'finish_reason': null,
        },
      ],
    });
    chunk({
      'choices': [
        {'index': 0, 'delta': <String, Object?>{}, 'finish_reason': finish},
      ],
    });
    chunk({'choices': <Object?>[], 'usage': usage});
    response.write('data: [DONE]\n\n');
    await response.close();
  });
  return server;
}

/// A raw gateway connection that keeps the events it receives.
class _GatewayTap {
  _GatewayTap(this.rpc) {
    _subscription = rpc.events.listen(_events.add);
  }

  final GatewayRpcClient rpc;
  final _events = <GatewayEvent>[];
  late final StreamSubscription<GatewayEvent> _subscription;

  List<GatewayEvent> eventsOf(String sessionId) => [
    for (final event in _events)
      if (event.sessionId == sessionId) event,
  ];

  List<String> types(String sessionId) => [
    for (final event in eventsOf(sessionId)) event.type,
  ];

  /// Whether [sessionId] reported that it stopped running after its last
  /// `message.complete`.
  bool idleAfterComplete(String sessionId) {
    final events = eventsOf(sessionId);
    final completed = events.lastIndexWhere(
      (e) => e.type == 'message.complete',
    );
    return completed >= 0 &&
        events
            .skip(completed + 1)
            .any(
              (e) => e.type == 'session.info' && e.payload['running'] == false,
            );
  }

  /// Waits until [condition] holds, and fails naming [what] when it does not
  /// within a minute.
  Future<void> until(bool Function() condition, String what) async {
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (!condition()) {
      if (DateTime.now().isAfter(deadline)) {
        fail('timed out waiting for $what');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<void> close() async {
    await _subscription.cancel();
    await rpc.close();
  }
}

/// One raw HTTP answer: status, lower-cased headers and the body bytes.
typedef _Answer = ({int status, Map<String, String> headers, Uint8List body});
