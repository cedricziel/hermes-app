import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../auth/auth_controller.dart';
import '../auth/connect_failure.dart';
import '../auth/server_address.dart';
import '../settings/report_bug_link.dart';
import '../theme/app_icons.dart';
import '../theme/hermes_theme.dart';
import '../theme/platform_chrome.dart';
import 'widgets/cleartext_server_alert.dart';
import 'widgets/connection_setup_field.dart';

final _vpnGuide = Uri.parse(
  'https://github.com/cedricziel/hermes-app#reaching-your-dashboard-over-a-vpn',
);

/// First-run screen: point the app at a `hermes dashboard` instance
/// (e.g. `http://192.168.1.20:9119`).
class ServerSetupScreen extends StatefulWidget {
  const ServerSetupScreen({super.key, this.initialUrl});
  final String? initialUrl;

  @override
  State<ServerSetupScreen> createState() => _ServerSetupScreenState();
}

class _ServerSetupScreenState extends State<ServerSetupScreen> {
  late final _controller = TextEditingController(
    text:
        widget.initialUrl ??
        context.read<AuthController>().savedServerUrl ??
        '',
  );
  String? _validationError;
  bool _asking = false;

  @override
  void didUpdateWidget(ServerSetupScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialUrl != null &&
        widget.initialUrl != oldWidget.initialUrl) {
      _controller.text = widget.initialUrl!;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final connecting = auth.state == HermesConnectionState.connecting;
    final failure = auth.lastFailure;
    final hint = failure == null
        ? null
        : connectHint(
            failure,
            platform: Theme.of(context).platform,
            vpnActive: auth.vpnActive,
          );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppIcon(AppIcons.hub, size: 56),
                  const SizedBox(height: 16),
                  Text(
                    'Connect to Hermes',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enter the address of your hermes dashboard.',
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Behind Tailscale or WireGuard? Enter its VPN address, '
                    'or run tailscale serve on the server for an https:// '
                    'address.',
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: context.hermesColors.link,
                    ),
                    onPressed: () => launchUrl(
                      _vpnGuide,
                      mode: LaunchMode.externalApplication,
                    ),
                    child: const Text('Read the VPN setup guide'),
                  ),
                  const SizedBox(height: 24),
                  ConnectionSetupField(
                    controller: _controller,
                    error: _validationError,
                    onSubmitted: (_) => _submit(auth),
                  ),
                  if (auth.state == HermesConnectionState.connectionError &&
                      auth.errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      auth.errorMessage!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (hint != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        hint,
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                  const SizedBox(height: 20),
                  if (platformChromeOf(context).isApple)
                    TextButton(
                      onPressed: connecting ? null : () => _submit(auth),
                      child: connecting ? _progress() : const Text('Connect'),
                    )
                  else
                    FilledButton(
                      onPressed: connecting ? null : () => _submit(auth),
                      child: connecting ? _progress() : const Text('Connect'),
                    ),
                  const ReportBugLink(),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.settingsAboutNotAffiliated,
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _progress() => const SizedBox.square(
    dimension: 20,
    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
  );

  Future<void> _submit(AuthController auth) async {
    if (auth.state == HermesConnectionState.connecting || _asking) return;
    setState(
      () => _validationError = _controller.text.trim().isEmpty
          ? 'Enter a URL'
          : null,
    );
    if (_validationError != null) return;
    FocusScope.of(context).unfocus();
    final text = _controller.text;
    final url = normalizeServerUrl(text);
    var allowCleartext = false;
    if (url != null && isCleartextToPublicHost(url)) {
      _asking = true;
      try {
        allowCleartext = await confirmCleartextServer(
          context,
          host: Uri.parse(url).host,
        );
      } finally {
        _asking = false;
      }
      if (!allowCleartext || !mounted) return;
    }
    await auth.connect(text, allowCleartext: allowCleartext);
  }
}
