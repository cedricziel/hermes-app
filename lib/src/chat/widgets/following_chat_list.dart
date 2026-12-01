import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/widgets.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart'
    show ChatController, ChatItem, ScrollToMessageMixin;
import 'package:flutter_chat_ui/flutter_chat_ui.dart'
    show ChatAnimatedList, InitialScrollToEndMode;
import 'package:provider/provider.dart';

import 'blank_list_watchdog.dart';
import 'transcript_jump.dart';
import '../../voice/voice_playback_scope.dart';
import '../../widgets/disclosure_toggled.dart';

/// A [ChatAnimatedList] that stays at the bottom while its content grows,
/// until the reader scrolls up, and follows again once they are back.
///
/// The package only scrolls when a message is inserted, not when one grows,
/// so a streaming reply ran off the bottom. Its scroll-to-bottom button then
/// took the gap for the reader having scrolled away and stopped following
/// inserts too. And its jump to the end on open stayed armed while a reply
/// kept growing a thread that had fit the screen, pulling a reader who
/// scrolled up back down; following covers the open as well.
///
/// Items appear and disappear without animating. An item still animating out
/// keeps a stale index in `SliverAnimatedList`, because the package's index
/// lookup no longer finds its message. Later inserts and removals then reorder
/// the sliver's children, and paint fails a null check in
/// `childMainAxisPosition`. Inserts take no time either, because an item
/// removed while it animates in keeps its insert duration.
///
/// Opening or closing a disclosure in the list (a tool group, reasoning, a
/// tool call's details; [DisclosureToggledNotification]) is followed only as
/// far as its header stays in view. A reader at the bottom who opened a tool
/// group above a long reply otherwise saw the list jump to the new end,
/// carrying the header and the calls it opened out of view, as if the tap had
/// done nothing. Following stops instead, so the group opens below its header,
/// and scrolling back to the bottom follows again. A disclosure at the end
/// (the live reasoning) still grows into view.
///
/// The watchdog stands down while that window lasts: the opening animation
/// resizes the list every frame without building an item, and would otherwise
/// read as a blank list and remount it, closing what the reader just opened.
///
/// While following a streaming reply it also arms [BlankListWatchdog]: if the
/// list churns its metrics but paints no items, it has lost its sliver state
/// (the blank-thread bug) and one remount recovers it, without losing any
/// message — they live in the controller above.
class FollowingChatList extends StatefulWidget {
  const FollowingChatList({
    super.key,
    required this.itemBuilder,
    this.onEndReached,
    this.topSliver,
    this.jumps,
  });

  /// A sliver above the first message, scrolling with the list.
  final Widget? topSliver;
  final ChatItem itemBuilder;
  final Future<void> Function()? onEndReached;

  /// Brings one message into view when Find in Conversation picks it.
  final TranscriptJump? jumps;

  @override
  State<FollowingChatList> createState() => _FollowingChatListState();
}

/// What a test asks the list that a reader cannot see.
@visibleForTesting
abstract interface class FollowingChatListHooks {
  /// Whether the list is still following the bottom.
  bool get followingForTest;
}

class _FollowingChatListState extends State<FollowingChatList>
    implements FollowingChatListHooks {
  /// How far above the bottom still counts as being there.
  static const _slack = 24.0;

  final _scroll = ScrollController();
  final _watchdog = BlankListWatchdog();
  var _following = true;
  var _dragging = false;

  /// A jump to the end is waiting for the frame that lays the list out.
  var _catchUpScheduled = false;

  /// A jump is moving the position right now. Its own scroll-end notification
  /// arrives inside the call; catching up from it would recurse.
  var _jumping = false;

  /// Bumped when the watchdog recovers: remounts the list under a fresh key.
  var _generation = 0;

  /// How long a toggled disclosure keeps its header from being followed away:
  /// longer than an expansion tile's animation.
  static const _toggleWindow = Duration(milliseconds: 500);

  /// The disclosure the reader just opened or closed, until [_toggleWindow]
  /// has passed.
  BuildContext? _toggled;
  Timer? _toggledTimer;

  @override
  void initState() {
    super.initState();
    widget.jumps?.addListener(_jump);
  }

  @override
  void didUpdateWidget(FollowingChatList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.jumps != widget.jumps) {
      oldWidget.jumps?.removeListener(_jump);
      widget.jumps?.addListener(_jump);
    }
  }

  @override
  void dispose() {
    widget.jumps?.removeListener(_jump);
    _toggledTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the message Find in Conversation picked into view. The reader
  /// asked for that message, so following stops, as after a scroll up.
  void _jump() {
    final id = widget.jumps?.messageId;
    if (id == null) return;
    _following = false;
    _watchdog.disarm();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.read<ChatController>() case final ScrollToMessageMixin list) {
        unawaited(
          list.scrollToMessage(
            id,
            alignment: 0.1,
            duration: const Duration(milliseconds: 200),
          ),
        );
      }
    });
  }

  ChatItem get _countingItemBuilder =>
      (
        context,
        message,
        index,
        animation, {
        messagesGroupingMode,
        messageGroupingTimeoutInSeconds,
        isRemoved,
      }) {
        _watchdog.onItemBuilt();
        return widget.itemBuilder(
          context,
          message,
          index,
          animation,
          messagesGroupingMode: messagesGroupingMode,
          messageGroupingTimeoutInSeconds: messageGroupingTimeoutInSeconds,
          isRemoved: isRemoved,
        );
      };

  bool _onNotification(Notification notification) {
    if (notification is DisclosureToggledNotification) {
      _toggled = notification.context;
      _toggledTimer?.cancel();
      _toggledTimer = Timer(_toggleWindow, () => _toggled = null);
      return false;
    }
    // Code blocks and tool output scroll on their own; only the list counts.
    if (notification is ViewportNotificationMixin && notification.depth > 0) {
      return false;
    }
    if (notification is ScrollStartNotification) {
      _dragging = notification.dragDetails != null;
      if (_dragging) _watchdog.disarm();
    } else if (notification is ScrollEndNotification) {
      _dragging = false;
      // Whatever grew during the drag went unfollowed.
      _catchUp();
    }
    if (notification is ScrollUpdateNotification) {
      final metrics = notification.metrics;
      if (metrics.maxScrollExtent - metrics.pixels <= _slack) {
        _following = true;
      } else if ((notification.scrollDelta ?? 0) < 0) {
        _following = false;
        _watchdog.disarm();
      }
    } else if (notification is ScrollMetricsNotification) {
      _catchUp();
    }
    return false;
  }

  void _catchUp() {
    if (_jumping || !_following || _dragging || !_scroll.hasClients) return;
    // Past the end too: the list first jumps to an estimated end, and once
    // it lays out the real items the end can move up by screens. iOS would
    // bounce back from there slowly, ignoring taps all the while.
    final position = _scroll.position;
    if (_carriesToggledAway(position)) {
      // The reader turned to that disclosure: it opens below its header,
      // which stays where it was tapped.
      _following = false;
      _watchdog.disarm();
      return;
    }
    if (position.pixels == position.maxScrollExtent) {
      _watchdogStep(position);
      return;
    }
    // A jump during layout moves the only scroll position while the sliver
    // still lays its children out: an item that grows or shrinks as it loads
    // (a thumbnail's placeholder, then its image) then takes the end with it,
    // and jumping again frame after frame disposed and recreated that row.
    // Outside layout a jump is safe and immediate, which keeps a single pump
    // settled; during layout one jump after the frame is enough, and a jump
    // already waiting covers this one.
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _jumpToEnd(position);
      _watchdogStep(position);
      return;
    }
    if (_catchUpScheduled) return;
    _catchUpScheduled = true;
    WidgetsBinding.instance.scheduleFrame();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _catchUpScheduled = false;
      if (!mounted || !_following || _dragging || !_scroll.hasClients) return;
      final position = _scroll.position;
      _jumpToEnd(position);
      _watchdogStep(position);
    });
  }

  /// Moves the list to its current end without letting the jump's own
  /// scroll-end notification start another catch-up.
  void _jumpToEnd(ScrollPosition position) {
    if (position.pixels == position.maxScrollExtent) return;
    _jumping = true;
    try {
      position.jumpTo(position.maxScrollExtent);
    } finally {
      _jumping = false;
    }
  }

  /// Following at the end of a non-empty list whose metrics churn (a reply
  /// is streaming): every such step without an item build counts against the
  /// blank-thread state. An empty list has no items to paint, so it never
  /// arms the watchdog.
  void _watchdogStep(ScrollPosition position) {
    if (_toggled == null &&
        position.maxScrollExtent > 0 &&
        _watchdog.onFollowingStep()) {
      _recover();
    }
  }

  /// Whether jumping to the end would scroll the header of the disclosure the
  /// reader just toggled above the top of the list.
  bool _carriesToggledAway(ScrollPosition position) {
    final toggled = _toggled;
    if (toggled == null || !toggled.mounted) return false;
    final box = toggled.findRenderObject();
    if (box == null || !box.attached) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return false;
    // The scroll offset that puts the header at the top of the list.
    final headerAtTop = viewport.getOffsetToReveal(box, 0).offset;
    return position.maxScrollExtent > headerAtTop + 0.5;
  }

  /// Remounts the list as the watchdog does, for tests of what survives it.
  @visibleForTesting
  void recoverForTest() => _recover();

  @override
  bool get followingForTest => _following;

  void _recover() {
    if (!mounted) return;
    setState(() => _generation++);
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    return VoicePlaybackScope(
      child: NotificationListener<Notification>(
        onNotification: _onNotification,
        child: KeyedSubtree(
          key: ValueKey(_generation),
          child: ChatAnimatedList(
            itemBuilder: _countingItemBuilder,
            scrollController: _scroll,
            // Short threads still need to accept a drag to dismiss the keyboard.
            physics: const AlwaysScrollableScrollPhysics(),
            onEndReached: widget.onEndReached,
            topSliver: widget.topSliver,
            initialScrollToEndMode: InitialScrollToEndMode.none,
            shouldScrollToEndWhenAtBottom: false,
            insertAnimationDuration: Duration.zero,
            removeAnimationDuration: Duration.zero,
          ),
        ),
      ),
    );
  }
}
