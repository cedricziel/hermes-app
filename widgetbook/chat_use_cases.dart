import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart'
    show ComposerHeightNotifier;
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/widgets/scroll_to_latest_button.dart';
import 'package:hermes_app/src/chat/attachments/draggable_attachment.dart';
import 'package:hermes_app/src/chat/chat_models.dart'
    show
        AttachmentKind,
        ChatAttachment,
        ThreadSearchHit,
        ToolCall,
        ToolCallStatus;
import 'package:hermes_app/src/chat/tool_progress.dart';
import 'package:hermes_app/src/chat/media/media_store.dart';
import 'package:hermes_app/src/chat/queued_prompt.dart';
import 'package:hermes_app/src/chat/slash_command.dart';
import 'package:hermes_app/src/chat/tool_value_budget.dart';
import 'package:hermes_app/src/chat/starter_prompts.dart';
import 'package:hermes_app/src/chat/thread_search.dart';
import 'package:hermes_app/src/chat/widgets/approval_card.dart';
import 'package:hermes_app/src/chat/widgets/attachment_views.dart';
import 'package:hermes_app/src/chat/widgets/chat_app_bar.dart';
import 'package:hermes_app/src/chat/widgets/chat_composer.dart';
import 'package:hermes_app/src/voice/dictation_controller.dart';
import 'package:hermes_app/src/voice/dictation_settings.dart';
import 'package:hermes_app/src/voice/dictation_view.dart';
import 'package:hermes_app/src/voice/voice_recording_view.dart';
import 'package:hermes_app/src/chat/widgets/chat_header.dart';
import 'package:hermes_app/src/theme/app_icons.dart';
import 'package:hermes_app/src/widgets/named_icon_button.dart';
import 'package:hermes_app/src/chat/widgets/clarify_card.dart';
import 'package:hermes_app/src/chat/widgets/day_separator.dart';
import 'package:hermes_app/src/chat/widgets/message_actions.dart';
import 'package:hermes_app/src/chat/widgets/message_time.dart';
import 'package:hermes_app/src/chat/widgets/quote_selection.dart';
import 'package:hermes_app/src/chat/widgets/relative_time.dart';
import 'package:hermes_app/src/chat/widgets/message_drag_grip.dart';
import 'package:hermes_app/src/chat/widgets/prompt_actions.dart';
import 'package:hermes_app/src/chat/widgets/reply_error_note.dart';
import 'package:hermes_app/src/providers/widgets/connect_model_card.dart';
import 'package:hermes_app/src/providers/widgets/provider_form_models.dart'
    show ConnectCardData, ConnectCardKind;
import 'package:hermes_app/src/chat/widgets/queued_prompts.dart';
import 'package:hermes_app/src/chat/widgets/reasoning_block.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_expansion.dart';
import 'package:hermes_app/src/chat/widgets/review_summary_note.dart';
import 'package:hermes_app/src/chat/widgets/subagent_card.dart';
import 'package:hermes_app/src/chat/widgets/thinking_indicator.dart';
import 'package:hermes_app/src/chat/widgets/sidebar_row.dart';
import 'package:hermes_app/src/chat/widgets/swipeable_thread_row.dart';
import 'package:hermes_app/src/chat/widgets/touch_row_menu.dart';
import 'package:hermes_app/src/chat/widgets/thread_actions_menu.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/chat/thread_housekeeping.dart';

import '../test/support/fake_hermes_server.dart';

import 'package:hermes_app/src/chat/activity/widgets/activity_panel.dart'
    show ActivityButton;
import 'package:hermes_app/src/profiles/widgets/profile_avatar.dart';
import 'package:hermes_app/src/chat/widgets/thread_search_view.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_progress.dart';
import 'package:hermes_app/src/chat/widgets/tool_arguments_view.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_group.dart';
import 'package:hermes_app/src/chat/widgets/unsupported_request_card.dart';
import 'package:hermes_app/src/chat/widgets/vault_request_card.dart';
import 'package:hermes_app/src/chat/widgets/welcome_view.dart';
import 'package:hermes_app/src/models/widgets/composer_model_pill.dart';
import 'package:hermes_app/src/share/shared_item.dart';
import 'package:provider/provider.dart';
import 'package:widgetbook/widgetbook.dart';

import 'catalog_drag_out_source.dart';
import 'fixtures.dart';
import 'frame.dart';
import 'platform_theme.dart';

Future<void> _answers(Object? _) =>
    Future<void>.delayed(const Duration(milliseconds: 600));

Future<void> _fails(Object? _) async => throw StateError('offline');

Future<void> _skips() =>
    Future<void>.delayed(const Duration(milliseconds: 600));

Future<void> _skipFails() async => throw StateError('offline');

Future<void> _vaultAnswers(String identifier, String password, String code) =>
    Future<void>.delayed(const Duration(milliseconds: 600));

Future<void> _vaultFails(
  String identifier,
  String password,
  String code,
) async => throw StateError('offline');

// A file whose bytes the message holds, so it can be dragged out.
final _draggableAttachment = ChatAttachment(
  name: 'quarterly-report.pdf',
  kind: AttachmentKind.file,
  size: 482113,
  bytes: Uint8List(8),
);

Widget _noStore(Widget child) =>
    Provider<MediaStore?>.value(value: null, child: child);

const _queued = [
  QueuedPrompt('Then bump the backoff cap to 30 s and open a PR.', []),
  QueuedPrompt('Also check whether the nightly job uses the same policy.', [
    SharedFile(path: '/tmp/nightly.yaml', name: 'nightly.yaml'),
  ]),
  QueuedPrompt('', [
    SharedFile(path: '/tmp/trace.png', name: 'trace.png', isImage: true),
  ]),
];

const _longBarTitle =
    'Plan the quarterly release, migrate the staging database and write up '
    'the rollback notes for the on-call team';

WidgetbookUseCase _phoneBar(
  String name,
  TargetPlatform platform, {
  double textScale = 1,
  double? width,
  String? title,
  bool persona = false,
  bool pill = false,
  Locale? locale,
}) => WidgetbookUseCase(
  name: name,
  builder: (context) {
    Widget bar(BuildContext context) {
      final text = title ?? threads[0].title;
      final below = chatTitleBelowBar(context);
      final avatar = persona
          ? ProfileAvatar(profile: messengerRecipients.first, size: 32)
          : null;
      return Scaffold(
        appBar: buildChatAppBar(
          context,
          leading: IconButton(
            icon: const Icon(Icons.menu),
            tooltip: 'Open navigation menu',
            onPressed: () {},
          ),
          title: below
              ? null
              : Row(
                  children: [
                    if (avatar != null) ...[avatar, const SizedBox(width: 8)],
                    Expanded(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
          bottom: below
              ? chatTitleBelowBarRow(context, text: text, avatar: avatar)
              : null,
          actions: [
            ThreadActionsButton(
              thread: threads[0],
              includeCopyTranscript: true,
            ),
            ActivityButton(open: false, waiting: 0, onPressed: () {}),
            NewChatButton(onPressed: () {}),
          ],
        ),
        body: pill
            ? Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ComposerModelPill(
                    options: modelOptions,
                    choice: null,
                    onChanged: (_) {},
                  ),
                ),
              )
            : null,
      );
    }

    Widget content = Theme(
      data: platformTheme(context, platform),
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          size: width == null
              ? MediaQuery.sizeOf(context)
              : Size(width, MediaQuery.sizeOf(context).height),
        ),
        child: Builder(builder: bar),
      ),
    );
    if (width != null) {
      // Wider than the viewport: draw at its own width, scaled to fit.
      content = FittedBox(
        child: SizedBox(width: width, height: 320, child: content),
      );
    }
    return locale == null
        ? content
        : Localizations.override(
            context: context,
            locale: locale,
            child: content,
          );
  },
);

WidgetbookUseCase _tool(String name, Widget card) =>
    WidgetbookUseCase(name: name, builder: (_) => frame(card));

/// A running [progressToolCall] with the report its server would send: the
/// store is made once per use case and disposed with it.
class _ProgressCard extends StatefulWidget {
  const _ProgressCard({this.percent, this.message});

  final int? percent;
  final String? message;

  @override
  State<_ProgressCard> createState() => _ProgressCardState();
}

class _ProgressCardState extends State<_ProgressCard> {
  late final ToolProgressStore _store = ToolProgressStore()
    ..update(
      progressToolCall.id,
      ToolProgress(
        progress: 42,
        total: 100,
        percent: widget.percent,
        message: widget.message,
      ),
    );

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ToolCallCard(call: progressToolCall, toolProgress: _store);
}

/// A run that grows by one call per press, to open a card and then see it
/// survive the next call starting.
class _GrowingToolRun extends StatefulWidget {
  const _GrowingToolRun();

  @override
  State<_GrowingToolRun> createState() => _GrowingToolRunState();
}

class _GrowingToolRunState extends State<_GrowingToolRun> {
  static const _later = [bridgeToolCall, runningToolCall];
  var _calls = const [terminalToolCall];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ToolCallGroup(calls: _calls),
      const SizedBox(height: 12),
      OutlinedButton(
        onPressed: _calls.length > _later.length
            ? null
            : () => setState(
                () => _calls = [..._calls, _later[_calls.length - 1]],
              ),
        child: const Text('Start next tool'),
      ),
    ],
  );
}

/// A group and a lone card whose open state is held in a store above them: open
/// either, press Remount (the list mounting anew, or a row scrolled away and
/// back), and both stay as they were.
class _RemountedToolRuns extends StatefulWidget {
  const _RemountedToolRuns();

  @override
  State<_RemountedToolRuns> createState() => _RemountedToolRunsState();
}

class _RemountedToolRunsState extends State<_RemountedToolRuns> {
  final _store = ToolCallExpansionStore();
  var _mounts = 0;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      KeyedSubtree(
        key: ValueKey(_mounts),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ToolCallGroup(
              calls: finishedToolRun,
              expansion: _store,
              expansionScope: 'run-1',
            ),
            const SizedBox(height: 12),
            ToolCallGroup(
              calls: const [terminalToolCall],
              expansion: _store,
              expansionScope: 'run-2',
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      OutlinedButton(
        onPressed: () => setState(() => _mounts++),
        child: Text('Remount (${_mounts}x)'),
      ),
    ],
  );
}

/// A thread menu as it opens from the header's button, for the catalog to
/// look at. The button gets a real [ThreadHousekeeping], as in the app, so
/// the menu has Rename, Pin, Archive and Delete around the export row.
class _OpenThreadMenu extends StatefulWidget {
  const _OpenThreadMenu({required this.exportJson, this.mac = false});

  final ExportJsonOffer exportJson;
  final bool mac;

  @override
  State<_OpenThreadMenu> createState() => _OpenThreadMenuState();
}

class _OpenThreadMenuState extends State<_OpenThreadMenu> {
  final _button = GlobalKey<ThreadActionsButtonState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _button.currentState?.open();
    });
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topRight,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: ThreadActionsButton(
        key: _button,
        thread: threads[0],
        includeCopyTranscript: true,
        exportJson: widget.exportJson,
        onOpenInNewWindow: widget.mac ? (_) {} : null,
        housekeeping: ThreadHousekeeping(
          repository: HermesChatRepository(FakeHermesServer().client().raw),
          threads: () => threads,
          profile: () => 'default',
          changed: () {},
          report: (_) {},
          removed: (_) {},
          history: (thread, {cancelled}) async => const [],
        ),
      ),
    ),
  );
}

WidgetbookUseCase _threadMenu(
  String name,
  TargetPlatform platform, {
  bool enabled = true,
  bool german = false,
}) => WidgetbookUseCase(
  name: name,
  builder: (context) {
    Widget menu = Theme(
      data: platformTheme(context, platform),
      child: _OpenThreadMenu(
        exportJson: ExportJsonOffer(onSelected: () {}, enabled: enabled),
        mac: platform == TargetPlatform.macOS,
      ),
    );
    if (german) {
      menu = Localizations.override(
        context: context,
        locale: const Locale('de'),
        child: menu,
      );
    }
    return menu;
  },
);

WidgetbookNode chatNode() => WidgetbookFolder(
  name: 'Chat',
  children: [
    WidgetbookComponent(
      name: 'ToolCallCard',
      useCases: [
        _tool(
          'Readable command arguments',
          const ToolArgumentsView(
            arguments: {
              'command': 'git status --short\nflutter test',
              'workdir': '/workspace/project',
              'timeout_s': 60,
              'background': false,
              'options': {
                'include_untracked': true,
                'paths': ['lib', 'test'],
              },
            },
          ),
        ),
        _tool('Running', const ToolCallCard(call: runningToolCall)),
        _tool('Running, timed', ToolCallCard(call: timedToolCall())),
        _tool(
          'Running with progress',
          const _ProgressCard(percent: 42, message: 'Indexing lib/src'),
        ),
        _tool(
          'Running, progress without a percentage',
          const _ProgressCard(message: 'Indexing lib/src'),
        ),
        _tool(
          'Progress line',
          const ToolCallProgress(
            progress: ToolProgress(
              progress: 42,
              total: 100,
              percent: 42,
              message: 'Indexing lib/src',
            ),
          ),
        ),
        _tool(
          'Progress line, message only',
          const ToolCallProgress(
            progress: ToolProgress(
              progress: 3,
              total: 12,
              message: 'Reading lib/src/chat',
            ),
          ),
        ),
        _tool('Preparing', const ToolCallCard(call: preparingToolCall)),
        _tool('Finished', const ToolCallCard(call: finishedToolCall)),
        _tool('Failed', const ToolCallCard(call: failedToolCall)),
        _tool('Cancelled', const ToolCallCard(call: cancelledToolCall)),
        _tool('Deferred tool', const ToolCallCard(call: bridgeToolCall)),
        _tool(
          'Deferred batch',
          const ToolCallCard(call: batchBridgeToolCall, initiallyOpen: true),
        ),
        _tool(
          'Deferred history',
          ToolCallCard(call: bridgeToolCall.copyWith(labels: [])),
        ),
        _tool(
          'WindowToolBody (hidden details)',
          const ToolCallCard(
            call: ToolCall(
              name: 'tool_call',
              summary: '',
              args: {
                'name': 'read_window_below',
                'arguments': <String, Object?>{},
              },
              result: '{"window":{"app":"Browser","title":"Private tab"},"platform":"macos"}',
              resultData: {
                'window': {
                  'app': 'Browser',
                  'title': 'Private tab',
                  'bounds': {'x': 1, 'y': 2, 'width': 3, 'height': 4},
                },
                'frontmost': {'app': 'Browser', 'title': 'Private tab'},
              },
            ),
            initiallyOpen: true,
          ),
        ),
        _tool(
          'Deferred preparing',
          const ToolCallCard(
            call: ToolCall(
              name: 'tool_call',
              summary: '',
              preparing: true,
              status: ToolCallStatus.running,
            ),
          ),
        ),
        _tool(
          'Deferred missing details',
          const ToolCallCard(
            call: ToolCall(name: 'tool_call', summary: ''),
          ),
        ),
        _tool(
          'Waiting on approval',
          ToolCallCard(
            call: approvalToolCall,
            approval: pendingApproval,
            onAnswerApproval: (_) async {},
          ),
        ),
        _tool(
          'Approval answered',
          ToolCallCard(
            call: approvalToolCall.withStatus(ToolCallStatus.completed),
            approval: pendingApproval.answered('once'),
            initiallyOpen: true,
          ),
        ),
        _tool(
          'Terminal',
          const ToolCallCard(call: terminalToolCall, initiallyOpen: true),
        ),
        _tool(
          'Web search',
          const ToolCallCard(call: webSearchToolCall, initiallyOpen: true),
        ),
        _tool(
          'Todo list',
          const ToolCallCard(call: todoToolCall, initiallyOpen: true),
        ),
        _tool(
          'Diff',
          const ToolCallCard(call: diffToolCall, initiallyOpen: true),
        ),
        ..._toolValueCards(),
      ],
    ),
    WidgetbookComponent(
      name: 'ToolCallGroup',
      useCases: [
        _tool('Single call', const ToolCallGroup(calls: [runningToolCall])),
        _tool('Finished run', const ToolCallGroup(calls: finishedToolRun)),
        _tool('Running', const ToolCallGroup(calls: runningToolRun)),
        _tool(
          'Deferred running',
          const ToolCallGroup(calls: [finishedToolCall, bridgeToolCall]),
        ),
        _tool('Failed', const ToolCallGroup(calls: failedToolRun)),
        _tool('Cancelled', const ToolCallGroup(calls: cancelledToolRun)),
        _tool('Opened card, next call starts', const _GrowingToolRun()),
        _tool('Opened, then remounted', const _RemountedToolRuns()),
        _tool(
          'Waiting on approval',
          ToolCallGroup(
            calls: waitingToolRun,
            approvals: const {1: pendingApproval},
            onAnswerApproval: (_, _) async {},
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'SubagentGroupCard',
      useCases: [
        _tool('Running', SubagentGroupCard(subagents: [timedSubagent()])),
        _tool(
          'Finished',
          const SubagentGroupCard(subagents: [completedSubagent]),
        ),
        _tool('Failed', const SubagentGroupCard(subagents: [failedSubagent])),
        _tool(
          'Batch, collapsed',
          const SubagentGroupCard(subagents: subagentBatch),
        ),
        _tool(
          'Batch, open',
          const SubagentGroupCard(
            subagents: subagentBatch,
            initiallyOpen: true,
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ReviewSummaryNote',
      useCases: [
        _tool('Memory', const ReviewSummaryNote(items: ['Memory updated'])),
        _tool(
          'Several changes',
          const ReviewSummaryNote(
            items: [
              'Memory updated',
              'User profile updated',
              "Skill 'deploy' patched",
            ],
          ),
        ),
        _tool(
          'Verbose, wrapping',
          const ReviewSummaryNote(
            items: [
              'Memory + Prefers short answers and metric units in every reply',
              "Skill 'release-notes' patched: \"Draft first\" → \"Draft, then check the tag\"",
            ],
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ChatHeader',
      useCases: [
        _tool(
          'No thread',
          ChatHeader(thread: null, onShowConnection: () {}, onNewChat: () {}),
        ),
        _tool(
          'Thread on the server',
          ChatHeader(
            thread: threads[0],
            onShowConnection: () {},
            onNewChat: () {},
          ),
        ),
        _tool(
          'Voice call available',
          ChatHeader(
            thread: threads[0],
            onShowConnection: () {},
            onNewChat: () {},
            callButton: NamedIconButton(
              label: 'Start voice call',
              icon: AppIcons.call,
              onPressed: () {},
            ),
          ),
        ),
        _tool(
          'Local thread',
          ChatHeader(
            thread: threads[2],
            onShowConnection: () {},
            onNewChat: () {},
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ChatAppBar',
      useCases: [
        _phoneBar('iOS', TargetPlatform.iOS),
        _phoneBar('iOS, text scale 2', TargetPlatform.iOS, textScale: 2),
        _phoneBar('Material (Android)', TargetPlatform.android),
        _phoneBar(
          'Material (Android), text scale 1.3 boundary',
          TargetPlatform.android,
          textScale: 1.3,
          persona: true,
          title: 'Weekly plan',
        ),
        _phoneBar(
          'Material (Android), large text, avatar, long title and all actions',
          TargetPlatform.android,
          textScale: 2,
          persona: true,
          title: _longBarTitle,
        ),
        _phoneBar(
          'Material (Android), text scale 3.1',
          TargetPlatform.android,
          textScale: 3.1,
          persona: true,
        ),
        _phoneBar(
          'Material (Android), large text, without persona',
          TargetPlatform.android,
          textScale: 2,
        ),
        _phoneBar(
          'Material (Android), large text, persona and model pill',
          TargetPlatform.android,
          textScale: 2,
          persona: true,
          pill: true,
        ),
        for (final scale in [1.3, 2.0, 3.1])
          _phoneBar(
            'Material (Android), short title, text scale $scale',
            TargetPlatform.android,
            textScale: scale,
            persona: true,
            title: 'Taxes',
          ),
        _phoneBar(
          'Material (Android), tablet width 800, text scale 1',
          TargetPlatform.android,
          width: 800,
          persona: true,
        ),
        _phoneBar(
          'Material (Android), tablet width 800, text scale 3.1',
          TargetPlatform.android,
          textScale: 3.1,
          width: 800,
          persona: true,
        ),
        _phoneBar(
          'Material (Android), large text, German',
          TargetPlatform.android,
          textScale: 2,
          locale: const Locale('de'),
          title: 'Wochenplanung für das Release',
          persona: true,
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ThreadActionsButton',
      useCases: [
        _tool(
          'Local thread: copy transcript only',
          ThreadActionsButton(thread: threads[2], includeCopyTranscript: true),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Thread actions menu',
      useCases: [
        _threadMenu('Export chat as JSON (Mac)', TargetPlatform.macOS),
        _threadMenu(
          'Export chat as JSON, running (Mac)',
          TargetPlatform.macOS,
          enabled: false,
        ),
        _threadMenu(
          'Export chat as JSON, German (Mac)',
          TargetPlatform.macOS,
          german: true,
        ),
        _threadMenu('Export chat as JSON (iPhone)', TargetPlatform.iOS),
        _threadMenu('Export chat as JSON (Material)', TargetPlatform.android),
        _threadMenu(
          'Export chat as JSON, running (Material)',
          TargetPlatform.android,
          enabled: false,
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'SwipeableThreadRow',
      useCases: [
        for (final (name, pinned) in [('Unpinned', false), ('Pinned', true)])
          WidgetbookUseCase(
            name: name,
            builder: (_) => frame(
              SwipeableThreadRow(
                title: 'Release notes',
                pinned: pinned,
                onAction: (_) {},
                child: SidebarRow(
                  selected: false,
                  onTap: () {},
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  child: const Text('Release notes'),
                ),
              ),
              maxWidth: 300,
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'TouchRowMenu',
      useCases: [
        for (final (name, pinned, canonical, open) in [
          ('Unpinned', false, false, false),
          ('Pinned', true, false, false),
          ('Menu open, unpinned', false, false, true),
          ('Menu open, pinned', true, false, true),
          ('Menu open, Bot Chat', false, true, true),
        ])
          WidgetbookUseCase(
            name: name,
            builder: (_) => frame(
              SizedBox(
                height: open ? 300 : null,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: TouchRowMenu(
                    title: 'Release notes',
                    pinned: pinned,
                    canonical: canonical,
                    initiallyOpen: open,
                    onAction: (_) {},
                    child: SidebarRow(
                      selected: false,
                      onTap: () {},
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      child: const Text(
                        'Release notes (long press for the menu)',
                      ),
                    ),
                  ),
                ),
              ),
              maxWidth: 360,
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'ThreadSearchField',
      useCases: [
        for (final (name, query) in [('Empty', ''), ('With query', 'backup')])
          WidgetbookUseCase(
            name: name,
            builder: (_) =>
                frame(ThreadSearchField(query: query, onChanged: (_) {})),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'ThreadSearchResults',
      useCases: [
        for (final (name, status, hits) in [
          ('Results', ThreadSearchStatus.done, searchHits),
          ('Searching', ThreadSearchStatus.loading, <ThreadSearchHit>[]),
          ('No match', ThreadSearchStatus.done, <ThreadSearchHit>[]),
          ('Failed', ThreadSearchStatus.failed, <ThreadSearchHit>[]),
        ])
          WidgetbookUseCase(
            name: name,
            builder: (_) => fill(
              ThreadSearchResults(
                query: 'backup',
                status: status,
                hits: hits,
                selectedId: 'thread-2',
                onOpen: (_) {},
              ),
              width: 300,
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'ApprovalCard',
      useCases: [
        _tool(
          'Pending',
          ApprovalCard(request: pendingApproval, onAnswer: _answers),
        ),
        _tool(
          'Answer fails',
          ApprovalCard(request: pendingApproval, onAnswer: _fails),
        ),
        _tool('Answered', ApprovalCard(request: answeredApproval)),
        _tool('Expired', ApprovalCard(request: expiredApproval)),
      ],
    ),
    WidgetbookComponent(
      name: 'ClarifyCard',
      useCases: [
        _tool(
          'Choices',
          ClarifyCard(request: singleChoiceClarify, onAnswer: _answers),
        ),
        _tool(
          'Free text',
          ClarifyCard(request: openClarify, onAnswer: _answers),
        ),
        _tool(
          'Several questions',
          ClarifyCard(request: batchClarify, onAnswer: _answers),
        ),
        _tool('Answered', ClarifyCard(request: answeredClarify)),
      ],
    ),
    WidgetbookComponent(
      name: 'UnsupportedRequestCard',
      useCases: [
        _tool(
          'Secret',
          UnsupportedRequestCard(request: secretRequest, onSkip: _skips),
        ),
        _tool(
          'Sudo',
          UnsupportedRequestCard(request: sudoRequest, onSkip: _skips),
        ),
        _tool(
          'Skip fails',
          UnsupportedRequestCard(request: secretRequest, onSkip: _skipFails),
        ),
        _tool('Skipped', UnsupportedRequestCard(request: skippedSecretRequest)),
        _tool('Expired', UnsupportedRequestCard(request: expiredSecretRequest)),
      ],
    ),
    WidgetbookComponent(
      name: 'VaultRequestCard',
      useCases: [
        _tool(
          'Save login',
          VaultRequestCard(request: saveLoginRequest, onAnswer: _vaultAnswers),
        ),
        _tool(
          'Save fails',
          VaultRequestCard(request: saveLoginRequest, onAnswer: _vaultFails),
        ),
        _tool(
          'Unlock manager',
          VaultRequestCard(
            request: vaultUnlockRequest,
            onAnswer: _vaultAnswers,
          ),
        ),
        _tool(
          'One-time code',
          VaultRequestCard(request: vaultCodeRequest, onAnswer: _vaultAnswers),
        ),
        _tool('Answered', VaultRequestCard(request: answeredVaultCodeRequest)),
        _tool('Declined', VaultRequestCard(request: declinedSaveLoginRequest)),
        _tool('Expired', VaultRequestCard(request: expiredSaveLoginRequest)),
      ],
    ),
    WidgetbookComponent(
      name: 'ReasoningBlock',
      useCases: [
        _tool('Folded', const ReasoningBlock(text: reasoningText)),
        _tool(
          'Long activity label',
          const ReasoningBlock(
            text: '',
            active: true,
            activity: 'Waiting for the interrupted reply to finish before continuing…',
          ),
        ),
        _tool(
          'Completed without reasoning text',
          const ReasoningBlock(text: '', initiallyExpanded: true),
        ),
        _tool(
          'Still reasoning',
          const ReasoningBlock(text: reasoningText, active: true),
        ),
        _tool(
          'Waiting for reasoning',
          const ReasoningBlock(text: '', active: true, initiallyExpanded: true),
        ),
        _tool(
          'Streaming expanded',
          const ReasoningBlock(
            text: reasoningText,
            active: true,
            initiallyExpanded: true,
          ),
        ),
        _tool(
          'Completed expanded',
          const ReasoningBlock(text: reasoningText, initiallyExpanded: true),
        ),
        WidgetbookUseCase(
          name: 'Reduce Motion',
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: frame(
              const ReasoningBlock(
                text: reasoningText,
                active: true,
                initiallyExpanded: true,
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'WelcomeView',
      useCases: [
        WidgetbookUseCase(
          name: 'Generic prompts',
          builder: (_) => WelcomeView(
            greetingName: 'Ada',
            prompts: buildStarterPrompts(const StarterContext()),
            onPick: (_) {},
          ),
        ),
        WidgetbookUseCase(
          name: 'Full context',
          builder: (_) => WelcomeView(
            greetingName: 'Ada',
            prompts: buildStarterPrompts(
              const StarterContext(
                failedJob: 'Nightly backup',
                kanbanTask: StarterTask(
                  'Move the auth service to the new OIDC provider and retire '
                  'the old password endpoint',
                  blocked: true,
                ),
                recentChat: StarterChat(id: 't1', title: 'Telegram pairing'),
                skill: 'nextcloud-notes',
              ),
            ),
            onPick: (_) {},
          ),
        ),
        WidgetbookUseCase(
          name: 'Kanban off, no name',
          builder: (_) => WelcomeView(
            greetingName: null,
            prompts: buildStarterPrompts(
              const StarterContext(
                failedJob: 'Nightly backup',
                recentChat: StarterChat(id: 't1', title: 'Telegram pairing'),
                skill: 'nextcloud-notes',
              ),
            ),
            onPick: (_) {},
          ),
        ),
        for (final (name, data) in [
          (
            'Card: Connect a model',
            const ConnectCardData(
              kind: ConnectCardKind.connect,
              profile: 'work',
            ),
          ),
          (
            'Card: Reconnect',
            const ConnectCardData(
              kind: ConnectCardKind.reconnect,
              profile: 'work',
              modelName: 'example-model-a',
              providerId: 'example-provider',
            ),
          ),
          (
            'Card: Hermes is loading your models (Check again)',
            const ConnectCardData(
              kind: ConnectCardKind.loading,
              profile: 'work',
            ),
          ),
        ])
          WidgetbookUseCase(
            name: name,
            builder: (_) => WelcomeView(
              greetingName: 'Ada',
              prompts: const [],
              onPick: (_) {},
              card: ConnectModelCard(data: data, onPressed: () {}),
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'MessageDragGrip',
      useCases: [
        _tool(
          'Finished reply (hover for the grip)',
          withCatalogDragOut(
            const MessageDragGrip(
              text: 'The build finished.\n\n- 42 tests passed',
              child: SizedBox(
                width: double.infinity,
                height: 72,
                child: Text('The build finished.\n\n- 42 tests passed'),
              ),
            ),
          ),
        ),
        _tool(
          'Sent message (hover for the grip)',
          withCatalogDragOut(
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: Colors.black12,
              child: const MessageDragGrip(
                text: 'Run the tests again',
                child: Text('Run the tests again'),
              ),
            ),
          ),
        ),
        _tool(
          'Streaming reply (gutter kept, no grip)',
          withCatalogDragOut(
            const MessageDragGrip(
              text: 'The build is still runn',
              enabled: false,
              child: Text('The build is still runn'),
            ),
          ),
        ),
        _tool(
          'Where drag-out does not exist, no grip',
          const MessageDragGrip(
            text: 'The build finished.',
            child: Text('The build finished.'),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ScrollToLatestButton',
      useCases: [
        for (final (name, value) in [('Shown', 1.0), ('Scaled away', 0.0)])
          WidgetbookUseCase(
            name: name,
            builder: (context) => Theme(
              data: platformTheme(context, TargetPlatform.android),
              child: ChangeNotifierProvider(
                create: (_) => ComposerHeightNotifier(),
                child: frame(
                  SizedBox(
                    height: 160,
                    child: Stack(
                      children: [
                        ScrollToLatestButton(
                          animation: AlwaysStoppedAnimation(value),
                          onPressed: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'ChatDaySeparator',
      useCases: [
        WidgetbookUseCase(
          name: 'Today',
          builder: (context) =>
              frame(ChatDaySeparator(label: context.l10n.chatWidgetsDayToday)),
        ),
        WidgetbookUseCase(
          name: 'Yesterday',
          builder: (context) => frame(
            ChatDaySeparator(label: context.l10n.chatWidgetsDayYesterday),
          ),
        ),
        WidgetbookUseCase(
          name: 'A date',
          builder: (context) => frame(
            ChatDaySeparator(
              label: daySeparatorLabel(
                context.l10n,
                DateTime(2026, 11, 20, 9),
                now: DateTime(2026, 12, 15),
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ChatMessageTime',
      useCases: [
        _tool('Morning', ChatMessageTime(time: DateTime(2026, 11, 30, 9, 5))),
        _tool('Evening', ChatMessageTime(time: DateTime(2026, 11, 30, 21, 40))),
      ],
    ),
    WidgetbookComponent(
      name: 'QuotableSelection',
      useCases: [
        WidgetbookUseCase(
          name: 'A reply that can be quoted',
          builder: (context) => frame(
            QuotableSelection(
              onQuote: (_) {},
              child: Text(
                'Select a sentence in this reply to quote it into the message '
                'box.',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Read-only reply',
          builder: (context) => frame(
            QuotableSelection(
              child: Text(
                'Select a sentence here: this surface has no message box, so '
                'it offers no Quote.',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'MessageActions',
      useCases: [
        _tool('Copy', const MessageActions(text: 'The build finished.')),
        _tool(
          'Copy, with its time',
          MessageActions(
            text: 'The build finished.',
            time: DateTime(2026, 11, 30, 10, 40),
          ),
        ),
        _tool(
          'Copy, with its time and duration',
          MessageActions(
            text: 'The build finished.',
            time: DateTime(2026, 11, 30, 10, 40),
            duration: const Duration(minutes: 1, seconds: 5),
          ),
        ),
        _tool(
          'Failed reply with its duration',
          MessageActions(
            text: 'Timed out',
            showCopy: false,
            time: DateTime(2026, 11, 30, 10, 40),
            duration: const Duration(seconds: 3),
            onRetry: () {},
          ),
        ),
        WidgetbookUseCase(
          name: 'Time and duration, largest text on a narrow screen',
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: frame(
              MessageActions(
                text: 'The build finished.',
                time: DateTime(2026, 11, 30, 10, 40),
                duration: const Duration(hours: 1, minutes: 5),
                onRetry: () {},
                onEdit: () {},
                onBranch: () {},
              ),
              maxWidth: 320,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Android touch targets',
          builder: (context) => Theme(
            data: platformTheme(context, TargetPlatform.android),
            child: frame(
              MessageActions(
                text: 'The build finished.',
                onRetry: () {},
                onEdit: () {},
                onBranch: () {},
              ),
            ),
          ),
        ),
        _tool(
          'Copy and retry',
          MessageActions(text: 'The build finished.', onRetry: () {}),
        ),
        _tool(
          'Copy, retry and edit',
          MessageActions(
            text: 'The build finished.',
            onRetry: () {},
            onEdit: () {},
          ),
        ),
        _tool(
          'Copy, retry, edit and branch',
          MessageActions(
            text: 'The build finished.',
            onRetry: () {},
            onEdit: () {},
            onBranch: () {},
          ),
        ),
        _tool(
          'Earlier reply: copy and branch',
          MessageActions(text: 'The build finished.', onBranch: () {}),
        ),
        _tool(
          'Branching',
          MessageActions(
            text: 'The build finished.',
            onRetry: () {},
            onEdit: () {},
            onBranch: () {},
            status: const TurnActionStatus(running: TurnAction.branch),
          ),
        ),
        _tool(
          'Read aloud',
          MessageActions(
            text: 'The build finished.',
            onRetry: () {},
            readAloud: ReadAloudState.idle,
            onReadAloud: () {},
          ),
        ),
        _tool(
          'Read aloud: preparing',
          MessageActions(
            text: 'The build finished.',
            onRetry: () {},
            readAloud: ReadAloudState.loading,
            onReadAloud: () {},
          ),
        ),
        _tool(
          'Read aloud: playing',
          MessageActions(
            text: 'The build finished.',
            onRetry: () {},
            readAloud: ReadAloudState.playing,
            onReadAloud: () {},
          ),
        ),
        _tool(
          'Read aloud: during a voice call',
          const MessageActions(
            text: 'The build finished.',
            readAloud: ReadAloudState.idle,
          ),
        ),
        _tool(
          'Retry only (failed reply)',
          MessageActions(text: 'Timed out', showCopy: false, onRetry: () {}),
        ),
        _tool(
          'Regenerated reply',
          MessageActions(
            text: 'The build finished.',
            regenerated: true,
            onRetry: () {},
            onEdit: () {},
            onBranch: () {},
            readAloud: ReadAloudState.idle,
            onReadAloud: () {},
          ),
        ),
        WidgetbookUseCase(
          name: 'Regenerated, largest text on a narrow screen',
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(3)),
            child: frame(
              MessageActions(
                text: 'The build finished.',
                regenerated: true,
                onRetry: () {},
                onEdit: () {},
                onBranch: () {},
                readAloud: ReadAloudState.idle,
                onReadAloud: () {},
              ),
              maxWidth: 320,
            ),
          ),
        ),
        _tool(
          'Regenerated and stopped',
          MessageActions(
            text: 'The job hit a',
            regenerated: true,
            stopped: true,
            onRetry: () {},
            onEdit: () {},
            onBranch: () {},
          ),
        ),
        _tool(
          'Stopped by the user',
          MessageActions(text: 'The job hit a', stopped: true, onRetry: () {}),
        ),
        WidgetbookUseCase(
          name: 'Stopped, largest text on a narrow screen',
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(3)),
            child: frame(
              MessageActions(
                text: 'The job hit a',
                stopped: true,
                onRetry: () {},
                onEdit: () {},
                onBranch: () {},
                readAloud: ReadAloudState.idle,
                onReadAloud: () {},
              ),
              maxWidth: 320,
            ),
          ),
        ),
        _tool(
          'Trying again',
          MessageActions(
            text: 'Timed out',
            showCopy: false,
            onRetry: () {},
            status: const TurnActionStatus(running: TurnAction.retry),
          ),
        ),
        WidgetbookUseCase(
          name: 'Taking the prompt back, largest text on a narrow screen',
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(3)),
            child: frame(
              MessageActions(
                text: 'The build finished.',
                onRetry: () {},
                onEdit: () {},
                readAloud: ReadAloudState.idle,
                onReadAloud: () {},
                status: const TurnActionStatus(running: TurnAction.edit),
              ),
              maxWidth: 320,
            ),
          ),
        ),
        _tool(
          'Taking the prompt back',
          MessageActions(
            text: 'The build finished.',
            onRetry: () {},
            onEdit: () {},
            status: const TurnActionStatus(running: TurnAction.edit),
          ),
        ),
        _tool(
          'Try again failed',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Builder(
                builder: (context) =>
                    ReplyErrorNote(context.l10n.chatReplyFailedGeneric),
              ),
              MessageActions(
                text: 'Timed out',
                showCopy: false,
                onRetry: () {},
                status: const TurnActionStatus(
                  problem: TurnActionProblem(
                    TurnAction.retry,
                    TurnProblemKind.unreachable,
                  ),
                ),
              ),
            ],
          ),
        ),
        _tool(
          'Edit refused by Hermes',
          MessageActions(
            text: 'The build finished.',
            onRetry: () {},
            onEdit: () {},
            status: const TurnActionStatus(
              problem: TurnActionProblem(
                TurnAction.edit,
                TurnProblemKind.rejected,
              ),
            ),
          ),
        ),
        _tool(
          'Hermes answered busy (not an error: nothing changed)',
          MessageActions(
            text: 'Timed out',
            showCopy: false,
            onRetry: () {},
            onEdit: () {},
            status: const TurnActionStatus(
              problem: TurnActionProblem(
                TurnAction.retry,
                TurnProblemKind.busy,
              ),
            ),
          ),
        ),
        _tool(
          'Held: the server may still run the turn',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Builder(
                builder: (context) =>
                    ReplyErrorNote(context.l10n.chatReplyFailedMayStillRun),
              ),
              MessageActions(
                text: 'Starting the build.',
                onRetry: () {},
                onEdit: () {},
                status: const TurnActionStatus(held: true),
              ),
            ],
          ),
        ),
        _tool(
          'Held, a failed reply that kept no text',
          MessageActions(
            text: '',
            showCopy: false,
            onRetry: () {},
            onEdit: () {},
            status: const TurnActionStatus(held: true),
          ),
        ),
        _tool(
          'Held, with Read aloud',
          MessageActions(
            text: 'Starting the build.',
            onRetry: () {},
            onEdit: () {},
            status: const TurnActionStatus(held: true),
            readAloud: ReadAloudState.idle,
            onReadAloud: () {},
          ),
        ),
        WidgetbookUseCase(
          name: 'Held, largest text on a narrow screen',
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(3)),
            child: frame(
              MessageActions(
                text: 'Starting the build.',
                onRetry: () {},
                onEdit: () {},
                status: const TurnActionStatus(held: true),
              ),
              maxWidth: 320,
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Busy answer, largest text on a narrow screen',
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(3)),
            child: frame(
              MessageActions(
                text: 'Starting the build.',
                onRetry: () {},
                onEdit: () {},
                status: const TurnActionStatus(
                  problem: TurnActionProblem(
                    TurnAction.retry,
                    TurnProblemKind.busy,
                  ),
                ),
              ),
              maxWidth: 320,
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'AttachmentCard',
      useCases: [
        _tool(
          'With size',
          _noStore(const AttachmentCard(attachment: pdfAttachment)),
        ),
        _tool(
          'Size unknown',
          _noStore(const AttachmentCard(attachment: relativeAttachment)),
        ),
        _tool(
          'Draggable on macOS (hover shows the file name)',
          withCatalogDragOut(
            _noStore(
              DraggableAttachment(
                attachment: _draggableAttachment,
                child: AttachmentCard(attachment: _draggableAttachment),
              ),
            ),
          ),
        ),
        _tool(
          'Not downloadable, so not draggable',
          withCatalogDragOut(
            _noStore(
              const DraggableAttachment(
                attachment: relativeAttachment,
                child: AttachmentCard(attachment: relativeAttachment),
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'QueuedPrompts',
      useCases: [
        _tool(
          'Waiting for the reply',
          QueuedPrompts(prompts: _queued.sublist(0, 1), onRemove: (_) {}),
        ),
        _tool(
          'Several, with attachments',
          QueuedPrompts(prompts: _queued, onRemove: (_) {}),
        ),
        _tool(
          'Paused after a stop',
          QueuedPrompts(
            prompts: _queued.sublist(0, 2),
            onRemove: (_) {},
            onSendNow: () {},
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ChatComposer',
      useCases: [
        _composer('Empty'),
        for (final phase in VoiceRecordingPhase.values)
          _composer('Voice attachment, ${phase.name}', recording: phase),
        _composer(
          'Voice attachment, ready to send',
          attachments: const [
            SharedFile(
              path: '/tmp/voice.wav',
              name: 'Voice message 7s.wav',
              mimeType: 'audio/wav',
            ),
          ],
        ),
        _composer('Text', text: 'Why did the nightly upload fail?'),
        _composer(
          'Slash suggestions',
          text: '/he',
          slashCommands: const [
            SlashCommand('/help', 'Show available commands'),
          ],
        ),
        _composer('Command running', text: '/help', commandRunning: true),
        _composer(
          'With attachments',
          attachments: const [
            SharedFile(path: '/tmp/report.pdf', name: 'report.pdf'),
            SharedFile(
              path: '/tmp/chart.png',
              name: 'chart.png',
              isImage: true,
            ),
          ],
        ),
        _composer('Replying with a queue', replying: true, queued: _queued),
        _composer('No model pill', pill: false),
        _composer('With the prompt library action', promptLibrary: true),
        _composer(
          'With the prompt library action, dictating',
          promptLibrary: true,
          dictation: DictationPhase.recording,
        ),
        _composer(
          'With the prompt library action, recording',
          promptLibrary: true,
          recording: VoiceRecordingPhase.recording,
        ),
        _composer('Dictation, idle', dictation: DictationPhase.idle),
        _composer('Dictation, recording', dictation: DictationPhase.recording),
        _composer(
          'Dictation, words in the field',
          text: 'Please $dictationLiveTranscript',
          dictation: DictationPhase.recording,
        ),
        _composer(
          'Dictation, through Hermes',
          text: 'Please',
          dictation: DictationPhase.recording,
          engine: DictationEngine.hermes,
        ),
        _composer(
          'Dictation, transcribing',
          text: 'Please $dictationLiveTranscript',
          dictation: DictationPhase.settling,
        ),
        _composer('Dictation failed', dictation: DictationPhase.failed),
        _composer('Dictation, no speech', dictation: DictationPhase.noSpeech),
        _composer('Dictation, no microphone', dictation: DictationPhase.denied),
      ],
    ),
    WidgetbookComponent(
      name: 'ThinkingIndicator',
      useCases: [
        _tool(
          'Thinking',
          ThinkingIndicator(
            startedAt: DateTime.now().subtract(const Duration(seconds: 4)),
            activity: 'Thinking…',
          ),
        ),
        _tool(
          'Running a tool, over a minute in',
          ThinkingIndicator(
            startedAt: DateTime.now().subtract(
              const Duration(minutes: 1, seconds: 12),
            ),
            activity: 'Running git_show…',
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'PromptActions',
      useCases: [
        WidgetbookUseCase(
          name: 'Edit available',
          builder: (_) => frame(PromptActions(onEdit: () {}), maxWidth: 320),
        ),
        WidgetbookUseCase(
          name: 'Not available',
          builder: (_) => frame(const PromptActions(), maxWidth: 320),
        ),
        ...onEachPlatform(
          'Edit available',
          (_) => frame(PromptActions(onEdit: () {}), maxWidth: 320),
        ),
        WidgetbookUseCase(
          name: 'German, edit available',
          builder: (context) => Localizations.override(
            context: context,
            locale: const Locale('de'),
            child: frame(PromptActions(onEdit: () {}), maxWidth: 320),
          ),
        ),
        WidgetbookUseCase(
          name: 'Largest text (3x)',
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(3)),
            child: frame(PromptActions(onEdit: () {}), maxWidth: 320),
          ),
        ),
      ],
    ),
  ],
);

WidgetbookUseCase _composer(
  String name, {
  String text = '',
  List<SharedFile> attachments = const [],
  bool replying = false,
  List<QueuedPrompt> queued = const [],
  bool pill = true,
  List<SlashCommand> slashCommands = const [],
  bool commandRunning = false,
  bool promptLibrary = false,
  DictationPhase? dictation,
  VoiceRecordingPhase? recording,
  DictationEngine engine = DictationEngine.device,
}) => WidgetbookUseCase(
  name: name,
  builder: (_) => frame(
    _Composer(
      recording: recording == null
          ? null
          : VoiceRecordingView(
              phase: recording,
              elapsed: const Duration(seconds: 7),
              onStart: () {},
              onFinish: () {},
              onCancel: () {},
            ),
      dictation: dictation == null
          ? null
          : DictationView(
              phase: dictation,
              levels: dictationLevels,
              elapsed: const Duration(seconds: 9),
              canRetry: dictation == DictationPhase.failed,
              engine: engine,
              onSend: () {},
              onStart: () {},
              onStop: () {},
              onCancel: () {},
              onRetry: () {},
              onDismiss: () {},
            ),
      text: text,
      attachments: attachments,
      replying: replying,
      queued: queued,
      pill: pill,
      slashCommands: slashCommands,
      commandRunning: commandRunning,
      promptLibrary: promptLibrary,
    ),
    maxWidth: 760,
  ),
);

class _Composer extends StatefulWidget {
  const _Composer({
    required this.text,
    required this.attachments,
    required this.replying,
    required this.queued,
    required this.pill,
    required this.slashCommands,
    required this.commandRunning,
    this.promptLibrary = false,
    this.dictation,
    this.recording,
  });

  final DictationView? dictation;
  final VoiceRecordingView? recording;

  final String text;
  final List<SharedFile> attachments;
  final bool replying;
  final List<QueuedPrompt> queued;
  final bool pill;
  final List<SlashCommand> slashCommands;
  final bool commandRunning;
  final bool promptLibrary;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChatComposer(
    controller: _text,
    onSend: (_) => _text.clear(),
    onAttach: () {},
    onOpenPromptLibrary: widget.promptLibrary ? () {} : null,
    attachments: widget.attachments,
    onRemoveAttachment: (_) {},
    replying: widget.replying,
    onStop: widget.replying ? () => _skips() : null,
    queued: widget.queued,
    onRemoveQueued: (_) {},
    slashCommands: widget.slashCommands,
    commandRunning: widget.commandRunning,
    dictation: widget.dictation,
    recording: widget.recording,
    modelPill: widget.pill
        ? ComposerModelPill(
            options: modelOptions,
            choice: null,
            onChanged: (_) {},
          )
        : null,
  );
}

String _keys(int n) => jsonEncode({
  for (var i = 0; i < n; i++)
    'key_$i': switch (i % 4) {
      0 => 'value $i',
      1 => i,
      2 => i.isEven,
      _ => [i, null],
    },
});

/// The generic card with its value views: JSON, code, plain text, limits,
/// hidden characters, a running call and a failed one with a JSON body.
List<WidgetbookUseCase> _toolValueCards() => [
  _tool(
    'Value: JSON input and result',
    ToolCallCard(
      call: ToolCall(
        name: 'search_issues',
        summary: '',
        args: const {'query': 'is:open label:bug', 'limit': 5},
        result: _keys(12),
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: JSON summary as input',
    const ToolCallCard(
      call: ToolCall(
        name: 'custom',
        summary: '{"command": "ls -la", "cwd": "/tmp"}',
        result: 'total 0',
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: 70-key JSON result',
    ToolCallCard(
      call: ToolCall(name: 'list_all', summary: '', result: _keys(70)),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: code output from a path extension',
    const ToolCallCard(
      call: ToolCall(
        name: 'read_file',
        summary: 'lib/main.dart',
        args: {'path': 'lib/main.dart'},
        result: "import 'package:flutter/material.dart';\n\n/// Starts the app.\nvoid main() {\n  runApp(const MyApp(title: 'Hermes', retries: 3));\n}\n",
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: plain text',
    const ToolCallCard(
      call: ToolCall(
        name: 'custom',
        summary: 'x',
        result: 'Build finished in 12.4 s\n3 warnings, 0 errors\nDone.',
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: very large (over 512 KB, plain, no tag)',
    ToolCallCard(
      call: ToolCall(
        name: 'custom',
        summary: 'x',
        result: List.generate(
          12000,
          (i) => 'line $i: ${'abc ' * 12}',
        ).join('\n'),
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: JSON over 64 KB (flat, no tree)',
    ToolCallCard(
      call: ToolCall(name: 'dump', summary: '', result: _keys(2400)),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: hidden characters',
    ToolCallCard(
      call: ToolCall(
        name: 'custom',
        summary: 'x',
        result:
            'rm -rf /tmp/${String.fromCharCode(0x202E)}gpj.txt\nzero${String.fromCharCode(0x200B)}width',
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: running, plain',
    ToolCallCard(
      call: ToolCall(
        name: 'custom',
        summary: '',
        status: ToolCallStatus.running,
        args: const {'query': 'x'},
        result: _keys(6),
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: failed with a JSON error body',
    ToolCallCard(
      call: ToolCall(
        name: 'fetch',
        summary: 'x',
        status: ToolCallStatus.error,
        result: '{"error": {"code": 503, "message": "upstream timed out"}}',
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: failed with a plain error',
    const ToolCallCard(
      call: ToolCall(
        name: 'fetch',
        summary: 'x',
        status: ToolCallStatus.error,
        result: 'connection reset by peer',
      ),
      initiallyOpen: true,
    ),
  ),
  _tool(
    'Value: long label at 2x text',
    MediaQuery.withClampedTextScaling(
      minScaleFactor: 2,
      maxScaleFactor: 2,
      child: ToolCallCard(
        call: ToolCall(
          name: 'mcp__github__list_pull_requests_for_repository',
          summary: '',
          result: _keys(8),
        ),
        initiallyOpen: true,
      ),
    ),
  ),
  _tool(
    'Value: colouring budget spent',
    ToolValueBudgetScope(
      budget: ToolValueBudget(maxChars: 2000),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++) ...[
            ToolCallCard(
              call: ToolCall(name: 'dump_$i', summary: '', result: _keys(60)),
              initiallyOpen: true,
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    ),
  ),
];
