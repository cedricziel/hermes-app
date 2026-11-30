import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/app_banner.dart';

/// Why the last create failed, above the page that asked for it while the
/// rows it has stay usable.
class ProfileCreateFailureBanner extends StatelessWidget {
  const ProfileCreateFailureBanner({
    super.key,
    required this.message,
    required this.onDismissed,
  });

  final String message;
  final VoidCallback onDismissed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: AppBanner(
      tone: AppBannerTone.error,
      title: message,
      action: TextButton(
        onPressed: onDismissed,
        child: Text(context.l10n.profilesCreateFailureDismiss),
      ),
    ),
  );
}
