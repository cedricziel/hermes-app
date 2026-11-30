import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

import 'package:provider/provider.dart';

import '../api/hermes_repositories.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_session_binding.dart';
import '../models/hermes_models_repository.dart';
import '../models/model_provider_option.dart';
import '../models/widgets/model_picker.dart';
import '../theme/app_icons.dart';
import '../widgets/adaptive_dialog.dart';
import '../widgets/grouped_list.dart';
import '../widgets/settings_scaffold.dart';
import 'hermes_profiles_repository.dart';
import 'widgets/new_profile_dialog.dart';
import 'widgets/profile_create_failure_banner.dart';
import 'widgets/profile_tile.dart';

/// Lists Hermes profiles and lets the user select the local chat recipient.
///
/// The chat lists sessions of [chatProfile], or the dashboard's own profile
/// when it is null. Selection moves the chat through [onSwitched] and leaves
/// the CLI default unchanged.
///
/// Each profile's default model, the one chats started afterwards use, can be
/// changed through [models] without switching to that profile.
class ProfilesScreen extends StatefulWidget {
  const ProfilesScreen({
    super.key,
    this.repository,
    this.models,
    this.chatProfile,
    this.onSwitched,
  });

  final HermesProfilesRepository? repository;
  final HermesModelsRepository? models;
  final String? chatProfile;
  final ValueChanged<String>? onSwitched;

  @override
  State<ProfilesScreen> createState() => _ProfilesScreenState();
}

class _ProfilesScreenState extends State<ProfilesScreen> {
  late final HermesProfilesRepository _repository;
  late final HermesModelsRepository? _models;
  ProfilesOverview? _overview;
  late String? _chatProfile = widget.chatProfile;
  bool _loading = true;
  bool _failed = false;
  int _selectionGeneration = 0;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? HermesRepositories.of(context).profiles;
    _models = widget.models ?? HermesRepositories.maybeOf(context)?.models;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final overview = await _repository.load();
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _changeModel(
    HermesModelsRepository models,
    HermesProfile profile,
  ) async {
    final options = await models
        .load(profile: profile.name)
        .then<ModelOptions?>((o) => o, onError: (Object _) => null);
    if (!mounted) return;
    if (options == null || options.providers.isEmpty) {
      _say('Could not load models');
      return;
    }
    final current = options.current;
    ModelChoice? picked;
    await showModelPicker(
      context,
      options: options,
      selected: current,
      withEffort: false,
      title: 'Default model',
      note:
          'New chats in ${profile.label} start with this model. '
          'Open chats keep theirs.',
      onChanged: (choice) => picked = choice,
    );
    final choice = picked;
    if (!mounted || choice == null) return;
    if (current != null && choice.sameModel(current)) return;
    if (!await _save(models, profile, choice) || !mounted) return;
    _say('New chats in ${profile.label} use ${choice.modelId}');
    await _load();
  }

  /// Saves [choice] as the default model of [profile]. When Hermes asks first
  /// because the model is expensive, the person is asked and the same request
  /// is sent again with the confirmation; declining saves nothing.
  Future<bool> _save(
    HermesModelsRepository models,
    HermesProfile profile,
    ModelChoice choice,
  ) async {
    var confirmed = false;
    while (true) {
      final String? warning;
      try {
        warning = await models.assignMain(
          choice,
          profile: profile.name,
          confirmExpensive: confirmed,
        );
      } on Object {
        if (mounted) _say('Could not change the default model');
        return false;
      }
      if (warning == null) return true;
      if (!mounted) return false;
      if (confirmed) {
        _say('Could not change the default model');
        return false;
      }
      confirmed = await showConfirmDialog(
        context,
        title: context.l10n.settingsHelperModelsConfirmTitle,
        message: warning,
        confirmLabel: context.l10n.settingsHelperModelsConfirmAction,
      );
      if (!confirmed) return false;
    }
  }

  String? get _shownInChat => _chatProfile ?? _overview?.current;

  Future<void> _choose(HermesProfile profile) async {
    final generation = ++_selectionGeneration;
    final name = profile.name;
    if (name == _shownInChat) return;
    List<HermesProfile> available;
    try {
      available = await _repository.list();
    } on Object {
      if (mounted && generation == _selectionGeneration) {
        _say('Could not switch profile');
      }
      return;
    }
    if (!mounted || generation != _selectionGeneration) return;
    if (!available.any((profile) => profile.name == name)) {
      _say('Could not switch profile');
      return;
    }
    setState(() => _chatProfile = name);
    widget.onSwitched?.call(name);
  }

  /// Why the last create failed, shown in the page that asked for it.
  String? _createFailure;

  /// The create whose answer may still change the banner.
  Object? _createSubmission;

  Future<void> _create() {
    final auth = _maybeRead<AuthController>();
    return createProfile(
      context,
      (name, {description}) async {
        await _repository.create(name, description: description);
        if (mounted) await _load();
      },
      // An expiry closes protected requests before the session is gone, and a
      // recovery reopens them under the same owner: only the stamp taken at
      // submission tells this screen its create was cancelled on the way.
      session: auth == null ? null : AuthSessionBinding(auth),
      onSubmitted: (submission) => _createSubmission = submission,
      // An answer belongs to the create that is still the latest: an older
      // one cannot clear a newer failure or report itself late.
      isCurrent: (submission) => identical(submission, _createSubmission),
      onFailure: (message) {
        if (!mounted) return;
        setState(() => _createFailure = message);
      },
      onSuccess: () {
        if (!mounted) return;
        setState(() => _createFailure = null);
      },
    );
  }

  /// A provider this screen can do without, as in a widget test.
  T? _maybeRead<T>() {
    try {
      return context.read<T>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _overview?.profiles.length;
    return SettingsScaffold(
      title: 'Profiles',
      subtitle: switch (count) {
        null => null,
        1 => '1 profile',
        _ => '$count profiles',
      },
      actions: [
        SettingsBarAction(
          key: const Key('profiles-new'),
          label: 'New Profile',
          icon: AppIcons.add,
          onPressed: _create,
        ),
      ],
      body: Column(
        children: [
          if (_createFailure case final failure?)
            ProfileCreateFailureBanner(
              message: failure,
              onDismissed: () => setState(() => _createFailure = null),
            ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading && _overview == null) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    final overview = _overview;
    if (_failed || overview == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load profiles'),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    final shown = _shownInChat;
    return GroupedListView(
      children: [
        GroupedSection(
          dividerIndent: GroupedMetrics.of(context).indentAfterTile,
          footer: shown == overview.active
              ? null
              : 'The chat shows $shown. The CLI default is ${overview.active}.',
          children: [
            for (final profile in overview.profiles)
              ProfileTile(
                key: ValueKey('profile-${profile.name}'),
                profile: profile,
                active: profile.name == overview.active,
                onTap: () => _choose(profile),
                onChangeModel: switch (_models) {
                  final models? => () => _changeModel(models, profile),
                  null => null,
                },
              ),
          ],
        ),
      ],
    );
  }
}
