import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../telemetry/report_bug.dart';
import '../../theme/hermes_theme.dart';
import '../chat_models.dart';
import '../media/media_source.dart';
import '../media/media_store.dart';
import '../media/quick_look.dart';
import '../media/quick_look_telemetry.dart';
import '../widgets/quick_look_target.dart';

/// Whether [attachment] has a file to work with: a path Hermes can serve and,
/// with [local], the bytes the history embedded or the file the user picked.
bool attachmentHasFile(
  ChatAttachment attachment,
  MediaStore? store, {
  required bool local,
}) =>
    store != null &&
    (attachment.fetchPath != null || (local && _isLocal(attachment)));

/// Whether making a file of [attachment] reads no server: the bytes or the
/// picked file are on this device.
bool _isLocal(ChatAttachment attachment) =>
    attachment.bytes != null || attachment.path != null;

/// [attachment] as a file in the media cache, which is where the system's
/// Quick Look, Open and Save read from. What the message embedded is written
/// there, a file the user picked is copied (the panel must not read outside
/// the app's container), and the rest is downloaded, once: the same file the
/// card's Open and a drag out of the app use.
///
/// [imageBytes] reuses a photo already loaded for its thumbnail. Without
/// [local] only the server's file is considered.
Future<File> stageAttachment(
  MediaStore store,
  ChatAttachment attachment, {
  required bool local,
  Uint8List? imageBytes,
}) {
  final bytes = local ? imageBytes ?? attachment.bytes : null;
  if (bytes != null) {
    return store.stageBytes(
      'embedded:${sha256.convert(bytes)}',
      attachment.name,
      bytes,
    );
  }
  final path = local ? attachment.path : null;
  final remote = attachment.fetchPath;
  if (path != null) {
    final copy = store.stageCopy(attachment.name, File(path));
    // A picked file that moved away may still be on the server.
    if (remote == null) return copy;
    return copy.onError<MediaFetchException>(
      (_, _) => store.file(remote, attachment.name),
    );
  }
  if (remote == null) {
    return Future.error(const MediaFetchException(MediaFailure.missing));
  }
  return store.file(remote, attachment.name);
}

/// What a widget showing an attachment needs to open, save and preview its
/// file: one request at a time, with the loading and failure states the
/// widget draws.
mixin AttachmentFileActions<T extends StatefulWidget> on State<T> {
  ChatAttachment get attachment;

  /// A request is running; the widget shows its loading state, and further
  /// requests are ignored until it ends.
  bool get busy => _busy;
  var _busy = false;

  /// Whether [attachment] has a file to open, save or preview. On a Mac that
  /// includes files on this device; elsewhere only the server's.
  bool get hasFile => attachmentHasFile(
    attachment,
    context.read<MediaStore?>(),
    local: quickLookTargetsAt(context),
  );

  /// Tells the user why the file could not be fetched.
  void failedToFetch(MediaFailure reason);

  /// A new request starts; the widget forgets an earlier failure.
  void clearFetchFailure() {}

  /// Makes the file and hands it to [then]. A request for a widget that has
  /// gone by the time the file arrived does nothing.
  ///
  /// With [preview], a failure is also reported to telemetry as a failed
  /// Quick Look. [local] also stages picked or embedded files when a client
  /// player, rather than Quick Look, consumes them. [imageBytes] reuses a
  /// photo's existing bytes instead of downloading it again.
  Future<void> useFile(
    Future<void> Function(MediaStore store, File file) then, {
    QuickLookTrigger? preview,
    bool? local,
    Uint8List? imageBytes,
  }) async {
    final store = context.read<MediaStore?>();
    final useLocal = local ?? quickLookTargetsAt(context);
    final requested = attachment;
    if (store == null ||
        _busy ||
        !attachmentHasFile(requested, store, local: useLocal)) {
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    final telemetry = QuickLookTelemetry.of(context);
    setState(() {
      _busy = true;
      clearFetchFailure();
    });
    try {
      final file = await stageAttachment(
        store,
        requested,
        local: useLocal,
        imageBytes: imageBytes,
      );
      if (!mounted || !identical(requested, attachment)) return;
      await then(store, file);
    } on MediaFetchException catch (e) {
      if (preview != null) {
        telemetry.failed(
          QuickLookSource.chat,
          preview,
          stage: _isLocal(attachment)
              ? QuickLookStage.stageLocal
              : QuickLookStage.download,
          reason: e.reason.name,
        );
      }
      if (mounted) failedToFetch(e.reason);
    } on Object catch (e, stack) {
      reportBug(e, stack, 'an attachment action');
      if (mounted) {
        messenger?.showSnackBar(
          SnackBar(content: Text(context.l10n.chatAttachmentsGenericError)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Wraps [child] so that, on macOS, it is selected by a click, opened by
  /// [onOpen] on a double-click, previewed with Space and offered the context
  /// menu (see [QuickLookTarget]). Elsewhere it is [child].
  Widget quickLookTarget({
    required Widget child,
    required VoidCallback? onOpen,
  }) {
    final available = hasFile;
    VoidCallback? preview(QuickLookTrigger trigger, {required bool toggle}) =>
        !available
        ? null
        : () => useFile(
            (store, file) =>
                showInQuickLook(store, file, trigger: trigger, toggle: toggle),
            preview: trigger,
          );
    return QuickLookTarget(
      borderRadius: BorderRadius.circular(kHermesRadius),
      onOpen: onOpen,
      onToggle: preview(QuickLookTrigger.key, toggle: true),
      onShow: preview(QuickLookTrigger.menu, toggle: false),
      onSave: available ? () => useFile(saveToDevice) : null,
      child: child,
    );
  }

  /// Hands [file] to the app the system has for its type.
  Future<void> openWithSystem(MediaStore store, File file) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final noApp = context.l10n.chatAttachmentsNoApp;
    if (!await store.open(file)) {
      messenger?.showSnackBar(SnackBar(content: Text(noApp)));
    }
  }

  /// Asks where to keep [file], under the attachment's name.
  Future<void> saveToDevice(MediaStore store, File file) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final name = attachment.name;
    final saved = context.l10n.chatAttachmentsSaved(name);
    if (await store.save(name, await file.readAsBytes())) {
      messenger?.showSnackBar(SnackBar(content: Text(saved)));
    }
  }

  /// Shows [file] in the Quick Look panel: with [toggle], closes the panel
  /// when it already shows it.
  Future<void> showInQuickLook(
    MediaStore store,
    File file, {
    required QuickLookTrigger trigger,
    required bool toggle,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final telemetry = QuickLookTelemetry.of(context);
    // Read before the await: the card may be gone when the panel answers.
    final failed = context.l10n.chatAttachmentsQuickLookFailed;
    switch (await store.showQuickLook(file, toggle: toggle)) {
      case QuickLookToggle.shown:
        telemetry.opened(QuickLookSource.chat, trigger);
      case QuickLookToggle.closed:
        break;
      case QuickLookToggle.failed:
        telemetry.failed(
          QuickLookSource.chat,
          trigger,
          stage: QuickLookStage.native,
          reason: 'unavailable',
        );
        messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }
}
