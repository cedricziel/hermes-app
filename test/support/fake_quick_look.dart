import 'dart:async';

import 'package:hermes_app/src/chat/media/quick_look.dart';

/// Stands in for the Quick Look panel: remembers what it was asked to show.
class FakeQuickLook implements QuickLook {
  FakeQuickLook({this.shows = true});

  /// Whether the panel manages to show a file.
  bool shows;

  /// The path the panel shows now, or null when it is closed.
  String? shown;

  /// Every path handed to [preview] or opened by [toggle], in order.
  final previewed = <String>[];

  /// When set, [preview] and [toggle] wait for it before answering, so a test
  /// can dispose the card while the panel has not answered yet.
  Completer<void>? hold;

  /// Completes as soon as the panel is asked to show something.
  bool get requested => _requested.isCompleted;
  final _requested = Completer<void>();

  /// Completes when this fake finishes handling a preview request.
  final _previewCompleted = Completer<void>();

  Future<void> get previewCompleted => _previewCompleted.future;

  var closes = 0;

  /// What the system says a double-click interval is; null when it cannot.
  Duration? interval;

  @override
  Future<Duration?> doubleClickInterval() async => interval;

  @override
  Future<bool> preview(String path) async {
    if (!_requested.isCompleted) _requested.complete();
    if (hold case final hold?) await hold.future;
    if (shows) {
      previewed.add(path);
      shown = path;
    }
    if (!_previewCompleted.isCompleted) _previewCompleted.complete();
    return shows;
  }

  @override
  Future<QuickLookToggle> toggle(String path) async {
    if (shown == path) {
      shown = null;
      return QuickLookToggle.closed;
    }
    return await preview(path) ? QuickLookToggle.shown : QuickLookToggle.failed;
  }

  @override
  Future<void> close() async {
    closes++;
    shown = null;
  }
}
