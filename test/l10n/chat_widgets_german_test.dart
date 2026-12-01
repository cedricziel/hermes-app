import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/session_usage/session_usage_card.dart';
import 'package:hermes_app/src/chat/session_usage/session_usage_controller.dart';
import 'package:hermes_app/src/chat/queued_prompt.dart';
import 'package:hermes_app/src/chat/widgets/approval_card.dart';
import 'package:hermes_app/src/chat/widgets/queued_prompts.dart';
import 'package:hermes_app/src/chat/widgets/vault_request_card.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_localizations.dart';

/// The chat widgets' own words, drawn in German: the area's extraction reads
/// the ARB files, so none of them falls back to English.
Widget _german(Widget child) => MaterialApp(
  theme: buildHermesLightTheme(platform: TargetPlatform.macOS),
  locale: const Locale('de'),
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: const [Locale('en'), Locale('de')],
  builder: (_, child) => AppThemeScopes(child: child!),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

/// A phone of 320 pt at 2x, where the longest German queue header still fits.
Widget _narrowGerman(Widget child) => MaterialApp(
  theme: buildHermesLightTheme(platform: TargetPlatform.iOS),
  locale: const Locale('de'),
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: const [Locale('en'), Locale('de')],
  builder: (context, child) => AppThemeScopes(
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: const TextScaler.linear(2)),
      child: child!,
    ),
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(width: 320, child: child),
    ),
  ),
);

void main() {
  testWidgets('the approval card and its choices read in German', (
    tester,
  ) async {
    await tester.pumpWidget(
      _german(
        const ApprovalCard(
          request: ApprovalRequest(
            requestId: 'r1',
            command: 'rm -rf build',
            description: '',
            choices: ['once', 'session', 'always', 'deny'],
          ),
        ),
      ),
    );
    expect(find.text('Bestätigung nötig'), findsOneWidget);
    expect(find.text('Einmal erlauben'), findsOneWidget);
    expect(find.text('Für diese Sitzung erlauben'), findsOneWidget);
    expect(find.text('Immer erlauben'), findsOneWidget);
    expect(find.text('Ablehnen'), findsOneWidget);
    expect(find.text('Approval needed'), findsNothing);
    expect(find.text('Allow once'), findsNothing);
  });

  testWidgets('an expired approval request reads in German', (tester) async {
    await tester.pumpWidget(
      _german(
        const ApprovalCard(
          request: ApprovalRequest(
            requestId: 'r1',
            command: 'rm -rf build',
            description: '',
            choices: ['once', 'deny'],
            status: InputRequestStatus.expired,
          ),
        ),
      ),
    );
    expect(find.text('Diese Anfrage ist abgelaufen'), findsOneWidget);
    expect(find.text('This request timed out'), findsNothing);
  });

  testWidgets('the session usage card and its metrics read in German', (
    tester,
  ) async {
    final owner = UsageScope(
      connection: Object(),
      sessionId: 'runtime',
      profile: 'work',
    );
    final controller = SessionUsageController()
      ..bind(
        owner,
        (_, _) async => {
          'model': 'scripted',
          'input': 5,
          'total': 8,
          'context_estimated': true,
        },
      );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_german(SessionUsageCard(controller: controller)));
    await tester.tap(find.text('Sitzungsnutzung'));
    await tester.pumpAndSettle();
    expect(find.text('Eingabe-Tokens: 5'), findsOneWidget);
    expect(find.text('Geschätzter Kontext'), findsOneWidget);
    expect(find.text('Modell: scripted'), findsOneWidget);
    expect(find.text('Input tokens: 5'), findsNothing);
    expect(find.text('Estimated context'), findsNothing);
  });

  testWidgets('the paused queue header fits a 320 pt phone at 2x in German', (
    tester,
  ) async {
    await tester.pumpWidget(
      _narrowGerman(
        QueuedPrompts(
          prompts: const [QueuedPrompt('Erste Nachricht', [])],
          onRemove: (_) {},
          onSendNow: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Warteschlange pausiert'), findsOneWidget);
    expect(find.text('Jetzt senden'), findsOneWidget);
    expect(find.text('Nächste senden'), findsNothing);

    // The recovered-queue wording is the longest one the card shows.
    await tester.pumpWidget(
      _narrowGerman(
        QueuedPrompts(
          prompts: const [QueuedPrompt('Erste Nachricht', [])],
          reviewRequired: true,
          onRemove: (_) {},
          onSendNow: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      find.text('Wiederhergestellte Warteschlange. Vor dem Senden prüfen.'),
      findsOneWidget,
    );
    expect(find.text('Nächste senden'), findsOneWidget);
  });

  testWidgets('an answered vault note starts with the manager name', (
    tester,
  ) async {
    await tester.pumpWidget(
      _german(
        const VaultRequestCard(
          request: VaultRequest(
            requestId: 'v1',
            kind: VaultKind.unlock,
            backend: 'onepassword',
            status: InputRequestStatus.answered,
            provided: true,
          ),
        ),
      ),
    );
    // Hermes sent no display name: the fallback is the sentence's subject, so
    // it may not carry a lowercase article.
    expect(find.text('Passwort-Manager entsperrt'), findsOneWidget);
    expect(find.text('der Passwort-Manager entsperrt'), findsNothing);
  });

  testWidgets('an opened tool call names its sections in German', (
    tester,
  ) async {
    await tester.pumpWidget(
      _german(
        const ToolCallCard(
          initiallyOpen: true,
          call: ToolCall(
            name: 'terminal',
            summary: 'ls',
            args: {'command': 'ls', 'cwd': '/tmp'},
            result: 'notes.txt',
          ),
        ),
      ),
    );
    expect(find.text('Rohe Argumente'), findsOneWidget);
    // The terminal view's own argument section, besides the raw arguments.
    expect(find.text('Argumente'), findsOneWidget);
    expect(find.text('Raw arguments'), findsNothing);
    expect(find.text('Arguments'), findsNothing);
  });
}
