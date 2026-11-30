import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/hermes_theme.dart';
import '../../theme/platform_chrome.dart';
import '../../widgets/named_icon_button.dart';

/// The action under a user prompt that takes it back into the composer to
/// change it.
///
/// One icon button at the platform's tap target, in the subtle colour of the
/// reply action bar. A null [onEdit] draws nothing: the prompt cannot be taken
/// back right now (a reply runs, the server may still run a turn, a queue
/// waits, or the server cannot undo), and an unavailable action is hidden.
class PromptActions extends StatelessWidget {
  const PromptActions({super.key, this.onEdit});

  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final edit = onEdit;
    if (edit == null) return const SizedBox.shrink();
    final android = isAndroid(context);
    final touch = platformChromeOf(context) == PlatformChrome.ios;
    final box = touch ? kAppleMinTapTarget : 32.0;
    return Padding(
      padding: EdgeInsets.only(top: touch ? 0 : 2),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: NamedIconButton(
          label: context.l10n.chatActionEdit,
          icon: AppIcons.edit,
          iconSize: 16,
          color: context.hermesColors.subtleText,
          onPressed: edit,
          visualDensity: touch || android
              ? VisualDensity.standard
              : VisualDensity.compact,
          constraints: BoxConstraints.tightFor(width: box, height: box),
          padding: EdgeInsets.zero,
          style: android
              ? IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.padded,
                  minimumSize: const Size.square(32),
                )
              : null,
        ),
      ),
    );
  }
}
