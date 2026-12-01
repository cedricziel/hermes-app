import 'package:material_ui/material_ui.dart';

import '../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../bot_mode/widgets/bot_handoff_body.dart';
import '../../theme/hermes_theme.dart';
import '../chat_models.dart';
import '../parts/chat_data_part_ingress.dart';
import '../parts/mcp/widgets/mcp_content_view.dart';
import '../tool_call_presentation.dart';
import '../tool_result.dart';
import '../web_search_result.dart';
import 'code_tool_bodies.dart';
import 'link_tool_bodies.dart';
import 'memory_tool_body.dart';
import 'rows_tool_body.dart';
import 'tool_body_registry.dart';
import 'tool_image_bodies.dart';

/// The views the standard tools have, tried in this order. The diff comes
/// first: a call that changed a file shows its diff, whatever the tool.
const standardToolBodyEntries = <ToolBodyEntry>[
  ToolBodyEntry(build: _diffBody),
  ToolBodyEntry(names: {'message_agent'}, build: BotHandoffBody.of),
  ToolBodyEntry(names: {'terminal'}, build: TerminalToolBody.of),
  ToolBodyEntry(names: {'web_search'}, build: WebSearchToolBody.of),
  ToolBodyEntry(names: {'todo_list', 'todo'}, build: TodoToolBody.of),
  ToolBodyEntry(names: {'memory'}, build: MemoryToolBody.of),
  ToolBodyEntry(names: {'read_file'}, build: ReadFileToolBody.of),
  ToolBodyEntry(names: {'write_file'}, build: WriteFileToolBody.of),
  ToolBodyEntry(names: {'browser_navigate'}, build: LinkToolBody.navigate),
  ToolBodyEntry(names: {'web_extract'}, build: LinkToolBody.extract),
  ToolBodyEntry(names: {'browser_get_images'}, build: ToolImagesBody.getImages),
  ToolBodyEntry(names: {'image_generate'}, build: ToolImagesBody.generate),
  ToolBodyEntry(names: {'browser_vision'}, build: ToolImagesBody.vision),
  // A structured part is drawn under the call, not in its details: the empty
  // body keeps the generic result and the rows table out of the way. Named
  // views above keep their own result (a memory-full warning included); only
  // a tool with no view of its own takes this entry.
  ToolBodyEntry(matches: _hasChatDataPart, build: _noBody),
  // An MCP server's CallToolResult, drawn item by item. Same rule: after every
  // named view and the structured part, before the rows fallback.
  ToolBodyEntry(build: McpContentView.of),
  // Last: a list of flat rows from a tool with no view of its own.
  ToolBodyEntry(fallback: true, build: RowsToolBody.of),
];

/// A deferred `tool_call` keeps the window tool's name in its arguments or
/// its labels, and its result is the window metadata. Both shapes must hide
/// it. The card picks this body before the registry, so a deferred call never
/// falls into the rows table with the metadata. Only the wrapper counts: an
/// ordinary tool whose own argument happens to be called `read_window_below`
/// keeps its result.
bool isWindowBridge(ToolCall call) {
  if (call.name == 'read_window_below') return true;
  if (call.name != 'tool_call') return false;
  if (call.labels.any((tool) => tool.name == 'read_window_below')) {
    return true;
  }
  final args = call.args;
  if (args == null) return false;
  if (args['name'] == 'read_window_below') return true;
  final calls = args['calls'];
  return calls is List &&
      calls.any(
        (entry) => entry is Map && entry['name'] == 'read_window_below',
      );
}

bool _hasChatDataPart(ToolCall call) => resolveChatDataPart(call).hasPart;

Widget? _noBody(ToolCall call) => const SizedBox.shrink();

Widget? _diffBody(ToolCall call) {
  // Live calls carry Hermes' rendered diff; a patch read from history has
  // only the plain one in its result.
  final diff = call.diff.trim().isNotEmpty
      ? call.diff
      : switch (call.resultData) {
          {'diff': final String diff} when diff.trim().isNotEmpty => diff,
          _ => '',
        };
  return diff.isEmpty ? null : ToolDiffBody(diff: diff);
}

const standardToolBodyRegistry = ToolBodyRegistry(standardToolBodyEntries);

/// What an opened [ToolCall] card shows for the tools that have a view of
/// their own — assistant-ui's per-tool renderers. Null for any other tool,
/// and for a call whose arguments or result are not the shape its view
/// expects, which then falls back to the generic input and result.
///
/// A new view is an entry in [standardToolBodyEntries].
Widget? toolCallBody(ToolCall call) => standardToolBodyRegistry.bodyFor(call);

const _mono = TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4);

/// The body's frame: a rule above, the card's inner padding, and a height
/// cap past which it scrolls.
class ToolBodyFrame extends StatelessWidget {
  const ToolBodyFrame({
    super.key,
    this.label,
    required this.child,
    this.maxHeight = 220,
  });

  final String? label;
  final Widget child;

  /// Null lets the body take its natural height, for a short notice that must
  /// not clip at large text sizes.
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = this.label;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outline)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != null) ...[
            Text(
              wellFormedText(label),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: context.hermesColors.subtleText,
              ),
            ),
            const SizedBox(height: 4),
          ],
          if (maxHeight == null)
            child
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight!),
              child: SingleChildScrollView(child: child),
            ),
        ],
      ),
    );
  }
}

/// The window bridge's answer goes to the agent only. The card never paints
/// the app names, titles or bounds the bridge sent, live or from history.
class WindowToolBody extends StatelessWidget {
  const WindowToolBody({super.key});

  static Widget? of(ToolCall call) => const WindowToolBody();

  @override
  Widget build(BuildContext context) => ToolBodyFrame(
    maxHeight: null,
    child: Text(context.l10n.chatWidgetsWindowDetailsHidden),
  );
}

/// A shell command: the command line, what it printed, why Hermes refused or
/// failed it, and its exit code when that was not 0.
class TerminalToolBody extends StatelessWidget {
  const TerminalToolBody({
    super.key,
    required this.command,
    required this.output,
    this.error = '',
    this.exitCode,
  });

  final String command;
  final String output;
  final String error;
  final int? exitCode;

  static TerminalToolBody? of(ToolCall call) {
    final command = call.args?['command'];
    if (command is! String || command.isEmpty) return null;
    final data = call.resultData;
    return TerminalToolBody(
      command: command,
      output: switch (data) {
        {'output': final String output} => output,
        _ => call.result,
      },
      error: toolResultError(data),
      exitCode: switch (data) {
        {'exit_code': final int code} => code,
        _ => null,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtle = context.hermesColors.subtleText;
    final failed = exitCode != null && exitCode != 0;
    return ToolBodyFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: r'$ ',
                  style: TextStyle(color: subtle),
                ),
                TextSpan(
                  text: wellFormedText(command),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            style: _mono.copyWith(color: scheme.onSurface),
          ),
          if (output.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            SelectableText(
              wellFormedText(output.trimRight()),
              style: _mono.copyWith(color: scheme.onSurface),
            ),
          ],
          if (error.isNotEmpty) ...[
            const SizedBox(height: 6),
            SelectableText(
              wellFormedText(error),
              style: TextStyle(fontSize: 12, color: scheme.error),
            ),
          ],
          if (failed) ...[
            const SizedBox(height: 6),
            Text(
              context.l10n.chatWidgetsToolExitCode(exitCode!),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: scheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A web search: the hits it found, title, address and snippet.
class WebSearchToolBody extends StatelessWidget {
  const WebSearchToolBody({super.key, required this.hits});

  final List<WebSearchHit> hits;

  static WebSearchToolBody? of(ToolCall call) {
    final hits = webSearchHits(call);
    return hits == null ? null : WebSearchToolBody(hits: hits);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtle = context.hermesColors.subtleText;
    return ToolBodyFrame(
      label: hits.isEmpty
          ? context.l10n.chatWidgetsToolSearchNoResults
          : context.l10n.chatWidgetsToolSearchResults(hits.length),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final hit in hits)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    wellFormedText(hit.title ?? hit.url),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  SelectableText(
                    wellFormedText(hit.url),
                    maxLines: 1,
                    style: TextStyle(fontSize: 11.5, color: scheme.primary),
                  ),
                  if (hit.description.isNotEmpty)
                    Text(
                      wellFormedText(hit.description),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: subtle),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One item of the agent's task list.
typedef TodoItem = ({String content, String status});

/// The agent's task list as the todo tool left it.
class TodoToolBody extends StatelessWidget {
  const TodoToolBody({super.key, required this.items});

  final List<TodoItem> items;

  static TodoToolBody? of(ToolCall call) {
    final todos = switch (call.resultData) {
      {'todos': final List todos} => todos,
      _ => switch (call.args) {
        {'todos': final List todos} => todos,
        _ => null,
      },
    };
    if (todos == null) return null;
    return TodoToolBody(
      items: [
        for (final item in todos)
          if (item case {'content': final String content})
            (
              content: content,
              status: item['status'] is String
                  ? item['status'] as String
                  : 'pending',
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtle = context.hermesColors.subtleText;
    return ToolBodyFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: switch (item.status) {
                      'completed' => AppIcon(
                        AppIcons.boxChecked,
                        size: 15,
                        color: context.hermesColors.success,
                      ),
                      'in_progress' => AppIcon(
                        AppIcons.boxPartial,
                        size: 15,
                        color: scheme.primary,
                      ),
                      'cancelled' => AppIcon(
                        AppIcons.boxCancelled,
                        size: 15,
                        color: subtle,
                      ),
                      _ => AppIcon(AppIcons.boxEmpty, size: 15, color: subtle),
                    },
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      wellFormedText(item.content),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: item.status == 'cancelled'
                            ? subtle
                            : scheme.onSurface,
                        decoration: item.status == 'cancelled'
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

final _ansi = RegExp(r'\x1B\[[0-9;]*m');

/// A unified diff, added lines green and removed ones red. Hermes colours
/// it for a terminal; those codes are dropped.
///
/// With [framed] false the diff is drawn bare, for a page of its own: no rule,
/// padding or height cap, and each line stays whole, scrolling sideways.
class ToolDiffBody extends StatelessWidget {
  const ToolDiffBody({super.key, required this.diff, this.framed = true});

  final String diff;
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtle = context.hermesColors.subtleText;
    final success = context.hermesColors.success;
    final lines = wellFormedText(diff)
        .replaceAll(_ansi, '')
        .trimRight()
        .split('\n')
        // Hermes heads its terminal rendering with a "┊ review diff" line.
        .where((line) => !line.trimLeft().startsWith('┊'))
        .toList();
    final text = SelectableText.rich(
      TextSpan(
        children: [
          for (final (i, line) in lines.indexed)
            TextSpan(
              text: i == lines.length - 1 ? line : '$line\n',
              style: switch (line) {
                _ when line.startsWith('+++') || line.startsWith('---') =>
                  TextStyle(color: subtle, fontWeight: FontWeight.w600),
                _ when line.startsWith('@@') => TextStyle(color: subtle),
                _ when line.startsWith('+') => TextStyle(
                  color: success,
                  backgroundColor: success.withValues(alpha: 0.10),
                ),
                _ when line.startsWith('-') => TextStyle(
                  color: scheme.error,
                  backgroundColor: scheme.error.withValues(alpha: 0.10),
                ),
                _ when line.contains(' → ') && i == 0 => TextStyle(
                  color: subtle,
                  fontWeight: FontWeight.w600,
                ),
                _ => null,
              },
            ),
        ],
      ),
      style: _mono.copyWith(color: scheme.onSurface),
    );
    if (framed) return ToolBodyFrame(child: text);
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: text);
  }
}
