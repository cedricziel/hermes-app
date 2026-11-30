import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../notifications/notification_settings.dart';
import 'job_form_controller.dart';
import 'job_form_screen.dart';
import 'schedule_actions.dart';
import 'schedule_models.dart';
import 'schedules_controller.dart';
import 'widgets/schedule_detail_view.dart';
import 'widgets/schedule_stop.dart';
import '../../l10n/l10n.dart';

/// Asks the chat to show the session of a run.
typedef OpenRun = void Function(CronRun run, CronJob job);

/// One job in full: how it is doing, what it does, and its runs.
class ScheduleDetail extends StatefulWidget {
  const ScheduleDetail({
    super.key,
    required this.controller,
    required this.job,
    required this.onOpenRun,
    this.showTitle = true,
  });

  final SchedulesController controller;
  final CronJob job;
  final OpenRun onOpenRun;

  /// Names the job above its sections; off where the bar already does.
  final bool showTitle;

  @override
  State<ScheduleDetail> createState() => _ScheduleDetailState();
}

class _ScheduleDetailState extends State<ScheduleDetail> {
  static const _pageSize = 20;
  static const _maxRuns = 100;

  List<CronRun>? _runs;
  bool _runsFailed = false;
  int _limit = _pageSize;
  int _load = 0;
  bool _stopping = false;
  String? _stopProblem;

  /// Set when the server has no cancel route, so the row is not offered again
  /// for this task.
  bool _stopUnsupported = false;

  SchedulesController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(ScheduleDetail old) {
    super.didUpdateWidget(old);
    if (old.job.key != widget.job.key) {
      _runs = null;
      _runsFailed = false;
      _limit = _pageSize;
      _stopping = false;
      _stopProblem = null;
      _stopUnsupported = false;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final job = widget.job;
    final load = ++_load;
    try {
      final epoch = _controller.captureActivity();
      final fresh = await _controller.reload(job);
      _controller.requireActivity(epoch);
      if (!mounted || load != _load) return;
      if (fresh == null) {
        _say('This task no longer exists');
        return;
      }
      await _loadRuns(load);
    } on SchedulesActivitySuspended {
      return;
    }
  }

  Future<void> _loadRuns(int load) async {
    try {
      final epoch = _controller.captureActivity();
      final runs = await _controller.loadRuns(widget.job, limit: _limit);
      _controller.requireActivity(epoch);
      if (!mounted || load != _load) return;
      setState(() {
        _runs = runs;
        _runsFailed = false;
        // A stop line belongs to the run that was going; once the history
        // shows none, it would sit under whatever ran next.
        if (!runs.any((run) => run.isLive)) _stopProblem = null;
      });
    } on SchedulesActivitySuspended {
      return;
    } on Object {
      if (!mounted || load != _load) return;
      setState(() => _runsFailed = true);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runNow() async {
    final l10n = context.l10n;
    try {
      final epoch = _controller.captureActivity();
      final message = await _controller.runNow(widget.job);
      _controller.requireActivity(epoch);
      _say(message ?? l10n.schedulesRunRequested);
      if (message == null) {
        await Future<void>.delayed(const Duration(seconds: 2));
        _controller.requireActivity(epoch);
        if (mounted) await _loadRuns(++_load);
      }
    } on SchedulesActivitySuspended {
      return;
    }
  }

  bool get _live => _runs?.any((run) => run.isLive) ?? false;

  /// Asks, then stops the run in progress. Nothing is sent when the question
  /// is dismissed, and a lost answer is not sent again. The answer belongs to
  /// the task the stop started on: a selection change ends the action quietly.
  Future<void> _stop() async {
    final l10n = context.l10n;
    final job = widget.job;
    try {
      final epoch = _controller.captureActivity();
      final confirmed = await confirmStopRun(context, job.title);
      if (!confirmed) return;
      _controller.requireActivity(epoch);
      if (!mounted || widget.job.key != job.key) return;
      setState(() {
        _stopping = true;
        _stopProblem = null;
      });
      final outcome = await _controller.stopRun(job);
      _controller.requireActivity(epoch);
      if (!mounted || widget.job.key != job.key) return;
      setState(() => _stopping = false);
      switch (outcome) {
        case RunStopOutcome.requested:
          _say(l10n.schedulesStopRunRequested);
        case RunStopOutcome.nothingRunning:
          _say(l10n.schedulesStopRunAlreadyFinished);
        case RunStopOutcome.refused:
          _say(l10n.schedulesStopRunRefused(job.title));
        case RunStopOutcome.unconfirmed:
          setState(() => _stopProblem = l10n.schedulesStopRunUnconfirmed);
        case RunStopOutcome.unsupported:
          setState(() => _stopUnsupported = true);
          _say(l10n.schedulesStopRunUnsupported);
          return;
        case RunStopOutcome.gone:
          _say(l10n.schedulesStopRunGone);
          return;
      }
      await _loadRuns(++_load);
    } on SchedulesActivitySuspended {
      if (mounted) setState(() => _stopping = false);
      return;
    }
  }

  Future<void> _togglePaused() async {
    try {
      final epoch = _controller.captureActivity();
      final message = await _controller.setPaused(
        widget.job,
        !widget.job.isPaused,
      );
      _controller.requireActivity(epoch);
      if (message != null) _say(message);
    } on SchedulesActivitySuspended {
      return;
    }
  }

  Future<void> _edit() async {
    try {
      final epoch = _controller.captureActivity();
      final saved = await Navigator.of(context).push<CronJob>(
        MaterialPageRoute(
          builder: (_) => JobFormScreen(
            controller: JobFormController(
              repository: _controller.repository,
              editing: widget.job,
            ),
          ),
        ),
      );
      _controller.requireActivity(epoch);
      if (saved != null && mounted) _controller.jobSaved(saved);
    } on SchedulesActivitySuspended {
      return;
    }
  }

  Future<void> _delete() => deleteScheduleJob(context, _controller, widget.job);

  bool get _canShowMore {
    final runs = _runs;
    return runs != null && runs.length >= _limit && _limit < _maxRuns;
  }

  void _showMore() {
    _limit = (_limit + _pageSize).clamp(0, _maxRuns);
    _loadRuns(++_load);
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final now = _controller.now;
    NotificationSettings? notifications;
    try {
      notifications = context.watch<NotificationSettings>();
    } on ProviderNotFoundException {
      notifications = null;
    }
    return ScheduleDetailView(
      job: job,
      now: now,
      runs: _runs,
      runsFailed: _runsFailed,
      showTitle: widget.showTitle,
      muted: notifications?.isMuted(job.key),
      onMutedChanged: notifications == null
          ? null
          : (muted) => notifications!.setMuted(job.key, muted),
      onRunNow: _runNow,
      onEdit: _edit,
      onTogglePaused: _togglePaused,
      onDelete: _delete,
      onStopRun: _stop,
      stopState: _stopping
          ? StopRunState.stopping
          : _live && !_stopUnsupported
          ? StopRunState.live
          : null,
      stopError: _stopProblem,
      onOpenRun: (run) => widget.onOpenRun(run, job),
      onRetryRuns: () => _loadRuns(++_load),
      onShowMoreRuns: _canShowMore ? _showMore : null,
    );
  }
}
