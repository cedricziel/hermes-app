import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;

import '../core/safe_notifier.dart';
import 'hermes_skills_hub_repository.dart';
import 'hermes_skills_repository.dart';
import 'skill_job.dart';
import 'skills_controller.dart';
import '../telemetry/report_bug.dart';

enum HubStatus { loading, ready, failed, unsupported }

/// Discovering skills on the hub, and running the jobs that change what is
/// installed. Works on the profile [skills] has selected.
///
/// Install is held here, not in a widget: it goes ahead only with a scan of
/// that very skill whose policy allows it, so no screen can skip the check.
class SkillsHubController extends ChangeNotifier with SafeNotifier {
  SkillsHubController({
    required this.repository,
    required this.skills,
    this.events = noopAppEventLogger,
    this.debounce = const Duration(milliseconds: 400),
    this.newJob = _defaultJob,
  });

  static const allSources = 'all';

  final HermesSkillsHubRepository repository;
  final SkillsController skills;
  final AppEventLogger events;
  final Duration debounce;
  final SkillJob Function(
    String title,
    Future<StartedJob> Function() start,
    Future<JobStatus?> Function(String) status,
  )
  newJob;

  HubStatus _status = HubStatus.loading;
  HubOverview _overview = const HubOverview();
  HubSearchResult? _results;
  bool _searching = false;
  bool _searchFailed = false;
  String _query = '';
  String _source = allSources;
  int _loadGeneration = 0;
  int _searchGeneration = 0;
  int _updateCheckGeneration = 0;
  Timer? _timer;
  SkillJob? _job;
  List<SkillHubUpdate> _updates = const [];
  bool _checkingUpdates = false;
  bool _updatesFailed = false;
  bool _updatesChecked = false;
  bool _updatesSupported = true;

  /// Whether a job sheet is on screen, which says the outcome itself.
  bool sheetOpen = false;

  static SkillJob _defaultJob(
    String title,
    Future<StartedJob> Function() start,
    Future<JobStatus?> Function(String) status,
  ) => SkillJob(title: title, start: start, status: status);

  HubStatus get status => _status;
  List<HubSource> get sources => _overview.sources;
  String get query => _query;
  String get source => _source;
  bool get searching => _searching;
  bool get searchFailed => _searchFailed;
  List<String> get timedOut => _results?.timedOut ?? const [];
  SkillJob? get job => _job;
  bool get busy => _job?.running ?? false;

  /// Hub-installed skills with an upstream update from the last check.
  List<SkillHubUpdate> get updates => _updates;
  bool get checkingUpdates => _checkingUpdates;
  bool get updatesFailed => _updatesFailed;

  /// Whether a check has answered; tells "up to date" from "not checked yet".
  bool get updatesChecked => _updatesChecked;

  /// False when the server predates the update-check route; the check row
  /// hides and the update job stays available.
  bool get updatesSupported => _updatesSupported;

  bool get isSearch => _query.trim().isNotEmpty;

  List<HubSkill> get featured =>
      isSearch ? const [] : _filtered(_overview.featured);

  List<HubSkill> get official {
    if (isSearch) return const [];
    final shown = {for (final s in featured) s.identifier};
    return _filtered(_overview.official)
        .where((s) => !shown.contains(s.identifier))
        .toList();
  }

  List<HubSkill> get results => _results?.results ?? const [];

  List<HubSkill> _filtered(List<HubSkill> all) => _source == allSources
      ? all
      : all.where((s) => s.source == _source).toList();

  Future<void> load({bool quiet = false}) async {
    final generation = ++_loadGeneration;
    if (!quiet) {
      _status = HubStatus.loading;
      notifyListeners();
    }
    try {
      final overview = await repository.overview(profile: skills.profile);
      if (generation != _loadGeneration) return;
      _overview = overview;
      _status = HubStatus.ready;
      if (isSearch) unawaited(_search());
    } on SkillsUnsupported {
      if (generation != _loadGeneration) return;
      _status = HubStatus.unsupported;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the skills hub');
      if (generation != _loadGeneration) return;
      if (quiet && _status == HubStatus.ready) return;
      _status = HubStatus.failed;
    }
    notifyListeners();
  }

  /// The profile changed: what was shown belongs to the other one.
  Future<void> reset() {
    _searchGeneration++;
    clearStale();
    _searching = false;
    _results = null;
    _overview = const HubOverview();
    return load();
  }

  /// Drops the update check of the previous profile without loading anything:
  /// a check in flight is dropped, and its answer cannot land on the new one.
  void clearStale() {
    _updateCheckGeneration++;
    _updates = const [];
    _checkingUpdates = false;
    _updatesFailed = false;
    _updatesChecked = false;
    _updatesSupported = true;
  }

  void setQuery(String value) {
    _query = value;
    _timer?.cancel();
    if (!isSearch) {
      _searchGeneration++;
      _results = null;
      _searching = false;
      _searchFailed = false;
      notifyListeners();
      return;
    }
    _searching = true;
    notifyListeners();
    _timer = Timer(debounce, _search);
  }

  void setSource(String id) {
    _source = id;
    notifyListeners();
    if (isSearch) {
      _timer?.cancel();
      unawaited(_search());
    }
  }

  Future<void> retrySearch() => _search();

  Future<void> _search() async {
    final generation = ++_searchGeneration;
    final text = _query.trim();
    if (text.isEmpty) return;
    _searching = true;
    _searchFailed = false;
    notifyListeners();
    try {
      final found = await repository.search(
        text,
        source: _source == allSources ? null : _source,
        profile: skills.profile,
      );
      if (generation != _searchGeneration) return;
      _results = found;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the skills hub');
      if (generation != _searchGeneration) return;
      _results = null;
      _searchFailed = true;
    }
    _searching = false;
    notifyListeners();
  }

  bool isInstalled(HubSkill skill) =>
      skill.installed ||
      _overview.installed.contains(skill.identifier) ||
      (_results?.installed.contains(skill.identifier) ?? false);

  /// The scan permits [scan]'s skill to be installed, given whether the user
  /// has confirmed a skill the server wants confirmation for.
  static bool permits(
    HubScan? scan,
    String identifier, {
    bool confirmed = false,
  }) {
    if (scan == null || scan.identifier != identifier) return false;
    return switch (scan.policy) {
      InstallPolicy.allow => true,
      InstallPolicy.ask => confirmed,
      InstallPolicy.block => false,
    };
  }

  /// Reads which hub-installed skills have an upstream update. Slow, so it is
  /// only ever started by the user, one at a time.
  Future<void> checkForUpdates() async {
    if (_checkingUpdates || busy || !_updatesSupported) return;
    final generation = ++_updateCheckGeneration;
    final profile = skills.profile;
    _checkingUpdates = true;
    _updatesFailed = false;
    notifyListeners();
    try {
      final updates = await repository.updates(profile: profile);
      if (generation != _updateCheckGeneration || disposed) return;
      _updates = updates;
      _updatesChecked = true;
      _log({
        'op': 'check_updates',
        'result': updates.isEmpty ? 'none' : 'found',
      });
    } on SkillsUnsupported {
      if (generation != _updateCheckGeneration || disposed) return;
      _updates = const [];
      _updatesSupported = false;
      _updatesFailed = false;
      _log({'op': 'check_updates', 'result': 'unsupported'});
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the skills hub updates');
      if (generation != _updateCheckGeneration || disposed) return;
      _updatesFailed = true;
      _log({'op': 'check_updates', 'result': 'failed'});
    }
    _checkingUpdates = false;
    notifyListeners();
  }

  /// Starts installing [skill]; null, and nothing sent, unless the scan
  /// permits it and no other job is running.
  SkillJob? install(HubSkill skill, HubScan? scan, {bool confirmed = false}) {
    if (busy || !permits(scan, skill.identifier, confirmed: confirmed)) {
      return null;
    }
    return _run(
      'Installing ${skill.name}',
      'install',
      () => repository.install(skill.identifier, profile: skills.profile),
      {
        'source': _bucket(skill.source, const {'official', 'github'}),
        'trust_level': _bucket(skill.trustLevel, const {
          'builtin',
          'trusted',
          'community',
        }),
        'policy': scan!.policy.name,
      },
    );
  }

  SkillJob? uninstall(String name) {
    if (busy) return null;
    return _run(
      'Uninstalling $name',
      'uninstall',
      () => repository.uninstall(name, profile: skills.profile),
    );
  }

  SkillJob? update() {
    if (busy) return null;
    return _run(
      'Updating hub skills',
      'update',
      () => repository.update(profile: skills.profile),
    );
  }

  SkillJob _run(
    String title,
    String op,
    Future<StartedJob> Function() start, [
    Map<String, Object> extra = const {},
  ]) {
    final job = newJob(title, start, repository.status);
    _job = job;
    notifyListeners();
    unawaited(_follow(job, op, extra));
    return job;
  }

  Future<void> _follow(
    SkillJob job,
    String op,
    Map<String, Object> extra,
  ) async {
    await job.run();
    if (disposed) return;
    _log({
      'op': op,
      ...extra,
      'result': switch (job.state) {
        JobState.succeeded => 'ok',
        JobState.failed => 'failed',
        _ => 'unknown',
      },
    });
    if (skills.disposed) return;
    if (job.state == JobState.succeeded && op == 'update') {
      _updates = const [];
      _updatesChecked = true;
    }
    await Future.wait([skills.load(quiet: true), load(quiet: true)]);
    notifyListeners();
  }

  /// Forgets a finished job once its result has been shown.
  void dismissJob() {
    if (_job == null || _job!.running) return;
    _job = null;
    notifyListeners();
  }

  /// The value when it is one of the fixed [known] words, else `other`, so a
  /// custom source (an `owner/repo` or a URL) never reaches an event.
  static String _bucket(String value, Set<String> known) =>
      known.contains(value) ? value : 'other';

  /// Attributes are fixed words from the caller, never an identifier, a name,
  /// search text or a log line; never breaks the job.
  void _log(Map<String, Object> attributes) {
    try {
      events('skills.job', attributes);
    } on Object {
      // Telemetry must not affect the app.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _job?.dispose();
    super.dispose();
  }
}
