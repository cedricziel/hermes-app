import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/theme/platform_chrome.dart';

import '../../l10n/l10n.dart';
import 'dialog_presentation.dart';

/// An alert that is a [CupertinoAlertDialog] on iOS and macOS and a Material
/// [AlertDialog] elsewhere. Build [actions] from [AppDialogAction].
class AppAlertDialog extends StatelessWidget {
  const AppAlertDialog({
    super.key,
    this.title,
    this.content,
    this.actions = const [],
    this.scrollable = false,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget> actions;

  /// Puts the title and the content in one scrolling region with the actions
  /// outside it, so a long text at the largest text size cannot push the
  /// actions out of view. A Cupertino alert already does this.
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    if (!platformChromeOf(context).isApple) {
      return AlertDialog(
        title: title,
        content: content,
        actions: actions,
        // Stacked at a large text size, the actions line up at the end.
        actionsOverflowAlignment: OverflowBarAlignment.end,
        scrollable: scrollable,
        // A long line (a server path) must not stretch the dialog across a
        // wide desktop window.
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      );
    }
    // Material fields inside the content still need a Material ancestor. A
    // Material resets the inherited text style and alignment, so the alert's
    // own (centred) default is read outside it and applied again inside.
    return CupertinoAlertDialog(
      title: title,
      content: content == null
          ? null
          : Builder(
              builder: (context) {
                final inherited = DefaultTextStyle.of(context);
                return Material(
                  type: MaterialType.transparency,
                  child: DefaultTextStyle(
                    style: inherited.style,
                    textAlign: inherited.textAlign,
                    softWrap: inherited.softWrap,
                    overflow: inherited.overflow,
                    maxLines: inherited.maxLines,
                    textWidthBasis: inherited.textWidthBasis,
                    textHeightBehavior: inherited.textHeightBehavior,
                    child: content!,
                  ),
                );
              },
            ),
      actions: actions,
    );
  }
}

/// A button of an [AppAlertDialog]: a [CupertinoDialogAction] on Apple
/// platforms; elsewhere a [FilledButton] when [isDefault], else a
/// [TextButton].
class AppDialogAction extends StatelessWidget {
  const AppDialogAction({
    super.key,
    required this.onPressed,
    required this.child,
    this.isDefault = false,
    this.isDestructive = false,
    this.filledOnMaterial = true,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool isDefault;
  final bool isDestructive;

  /// Whether the default action is a filled button on Material. A
  /// confirmation of a destructive action keeps both buttons plain text.
  final bool filledOnMaterial;

  @override
  Widget build(BuildContext context) {
    if (platformChromeOf(context) == PlatformChrome.macos) {
      return _MacDialogAction(
        onPressed: onPressed,
        builder: (activate) => CupertinoDialogAction(
          onPressed: activate,
          isDefaultAction: isDefault,
          isDestructiveAction: isDestructive,
          child: child,
        ),
      );
    }
    if (platformChromeOf(context).isApple) {
      return CupertinoDialogAction(
        onPressed: onPressed,
        isDefaultAction: isDefault,
        isDestructiveAction: isDestructive,
        child: child,
      );
    }
    if (isDefault && filledOnMaterial) {
      return FilledButton(onPressed: onPressed, child: child);
    }
    return TextButton(
      onPressed: onPressed,
      style: isDestructive
          ? TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            )
          : null,
      child: child,
    );
  }
}

class _MacDialogAction extends StatefulWidget {
  const _MacDialogAction({required this.onPressed, required this.builder});
  final VoidCallback? onPressed;
  final Widget Function(VoidCallback? activate) builder;

  @override
  State<_MacDialogAction> createState() => _MacDialogActionState();
}

class _MacDialogActionState extends State<_MacDialogAction> {
  bool _highlight = false;

  Object? _activate(Intent intent) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return null;
    widget.onPressed?.call();
    return null;
  }

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    enabled: widget.onPressed != null,
    onShowFocusHighlight: (value) => setState(() => _highlight = value),
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: _activate),
      ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
        onInvoke: _activate,
      ),
    },
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: _highlight
            ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
            : null,
      ),
      child: widget.builder(
        widget.onPressed == null
            ? null
            : () => _activate(const ActivateIntent()),
      ),
    ),
  );
}

/// A text field for a dialog: [CupertinoTextField] on Apple platforms.
class AppDialogTextField extends StatelessWidget {
  const AppDialogTextField({
    super.key,
    required this.controller,
    this.onSubmitted,
    this.hint,
    this.minLines = 1,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final ValueChanged<String>? onSubmitted;
  final String? hint;
  final int minLines;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    if (platformChromeOf(context).isApple) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: CupertinoTextField(
          controller: controller,
          autofocus: true,
          placeholder: hint,
          minLines: minLines,
          maxLines: maxLines,
          onSubmitted: onSubmitted,
          clearButtonMode: OverlayVisibilityMode.editing,
        ),
      );
    }
    return TextField(
      controller: controller,
      autofocus: true,
      minLines: minLines,
      maxLines: maxLines,
      decoration: InputDecoration(hintText: hint),
      onSubmitted: onSubmitted,
    );
  }
}

/// Asks [title] (with an optional [message]) and answers true only when the
/// user taps [confirmLabel]. Dismissing or cancelling answers false.
///
/// On Material, [filled] picks a filled over a plain confirm button.
///
/// With [cancelIsDefault] Cancel is the default action on Apple platforms
/// (drawn bold) and the confirm button is not, for a question whose safe
/// answer is to stop; Material then shows two text buttons. This only picks
/// what is emphasised: nothing here binds the Return key to it.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  bool filled = true,
  bool cancelIsDefault = false,
  ValueListenable<bool>? dismissWhen,
}) async =>
    await showConfirmDialogOrDismissed(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      destructive: destructive,
      filled: filled,
      cancelIsDefault: cancelIsDefault,
      dismissWhen: dismissWhen,
    ) ??
    false;

/// Like [showConfirmDialog], but answers null when the dialog was closed
/// without a choice (a tap outside, the back button, or [dismissWhen]), for a
/// question where closing must not count as either button.
Future<bool?> showConfirmDialogOrDismissed(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  bool filled = true,
  bool cancelIsDefault = false,
  ValueListenable<bool>? dismissWhen,
}) async {
  final cancelText = cancelLabel ?? context.l10n.widgetsCancel;
  return showAppDialog<bool>(
    context: context,
    builder: (dialog) => _DismissWhen(
      when: dismissWhen,
      child: confirmAlert(
        dialog,
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelText,
        destructive: destructive,
        filled: filled,
        cancelIsDefault: cancelIsDefault,
        onCancel: () => Navigator.pop(dialog, false),
        onConfirm: () => Navigator.pop(dialog, true),
      ),
    ),
  );
}

/// The alert [showConfirmDialog] shows, as a widget: a caller that keeps the
/// plain widget for a catalog or its own host builds it here so the wording
/// and the button policy cannot drift from every other confirmation.
Widget confirmAlert(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  bool filled = true,
  bool cancelIsDefault = false,
  required VoidCallback onCancel,
  required VoidCallback onConfirm,
}) => AppAlertDialog(
  // At a large text size the title and text scroll together and the actions
  // stay in view.
  scrollable: true,
  title: Text(title),
  content: message == null ? null : Text(message),
  actions: [
    AppDialogAction(
      isDefault: cancelIsDefault && platformChromeOf(context).isApple,
      onPressed: onCancel,
      child: Text(cancelLabel ?? context.l10n.widgetsCancel),
    ),
    AppDialogAction(
      isDefault: filled && !cancelIsDefault,
      isDestructive: destructive,
      onPressed: onConfirm,
      child: Text(confirmLabel),
    ),
  ],
);

/// Asks whether to go through with a destructive action: Cancel is the
/// default (bold on Apple platforms, Return on the Mac) and [confirmLabel] is
/// the destructive button, red, never filled. On Material both are plain text
/// buttons, Cancel first. Answers true only when the user confirmed.
Future<bool> showDestructiveConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required String cancelLabel,
  ValueListenable<bool>? dismissWhen,
}) => showConfirmDialog(
  context,
  title: title,
  message: message,
  confirmLabel: confirmLabel,
  cancelLabel: cancelLabel,
  destructive: true,
  filled: false,
  cancelIsDefault: true,
  dismissWhen: dismissWhen,
);

/// Closes the dialog it is in, answering false, once [when] turns true: the
/// thing the dialog asks about is gone.
class _DismissWhen extends StatefulWidget {
  const _DismissWhen({required this.when, required this.child});

  final ValueListenable<bool>? when;
  final Widget child;

  @override
  State<_DismissWhen> createState() => _DismissWhenState();
}

class _DismissWhenState extends State<_DismissWhen> {
  @override
  void initState() {
    super.initState();
    widget.when?.addListener(_check);
    // Already true when the dialog opens: it closes at once.
    _check();
  }

  var _done = false;

  void _check() {
    if (widget.when?.value != true || _done) return;
    // Not while the tree is being built or torn down.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _close())
      ..scheduleFrame();
  }

  void _close() {
    if (_done || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    _done = true;
    // A dialog under another route is removed where it is; either way it
    // answers false once.
    if (route.isCurrent) {
      Navigator.of(context).pop(false);
    } else {
      Navigator.of(context).removeRoute(route, false);
    }
  }

  @override
  void dispose() {
    widget.when?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
