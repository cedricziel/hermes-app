import 'package:dio/dio.dart';
import 'package:hermes_api/hermes_api.dart';

import 'job_draft.dart';
import 'schedule_models.dart';

/// The server refused a cron request and said why (`{"detail": "..."}`).
class CronException implements Exception {
  const CronException(this.message, {this.status});

  final String message;
  final int? status;

  bool get isNotFound => status == 404;

  /// The server answered 404 because this job does not exist, not because the
  /// route does. Hermes answers "Job not found"; a missing route answers
  /// FastAPI's "Not Found".
  bool get isJobGone =>
      isNotFound && message.trim().toLowerCase() == 'job not found';

  @override
  String toString() => message;
}

Future<T> _guard<T>(Future<T> Function() run) async {
  try {
    return await run();
  } on DioException catch (e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    final detail = data is Map ? data['detail'] : null;
    if (detail is String) throw CronException(detail, status: status);
    if (detail is List && detail.isNotEmpty && detail.first is Map) {
      final message = (detail.first as Map)['msg'];
      if (message is String) throw CronException(message, status: status);
    }
    if (status != null) {
      throw CronException('The server answered $status', status: status);
    }
    rethrow;
  }
}

/// A job listing, and whether it holds every row the server sent.
typedef CronJobListing = ({List<CronJob> jobs, bool complete});

/// Reads and changes the dashboard's scheduled tasks through the generated
/// [DefaultApi].
///
/// The cron routes declare no response schema, so bodies are parsed by hand
/// into the models in `schedule_models.dart`, skipping rows that don't fit.
class HermesCronRepository {
  HermesCronRepository(this._api);

  final DefaultApi _api;

  /// Whether the server has the cron routes. Any failure, including a server
  /// too old to have them, reads as no: the app never offers a feature it
  /// cannot confirm.
  Future<bool> isAvailable() async => await availability() ?? false;

  /// Like [isAvailable], but null when the server could not be asked
  /// (offline, timed out, a server error), as opposed to lacking the routes.
  Future<bool?> availability() async {
    try {
      await _api.getCronDeliveryTargetsApiCronDeliveryTargetsGet();
      return true;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      return status == null || status >= 500 ? null : false;
    } on Object catch (_) {
      return false;
    }
  }

  /// The jobs of [profile], or of every profile for `all`.
  Future<List<CronJob>> listJobs({String? profile}) async =>
      (await listJobsChecked(profile: profile)).jobs;

  /// Like [listJobs], and whether the answer held every job: false when the
  /// body was not a list or a row could not be read. Only a complete listing
  /// may stand for the set of jobs that exist.
  Future<CronJobListing> listJobsChecked({String? profile}) => _guard(() async {
    final response = await _api.listCronJobsApiCronJobsGet(profile: profile);
    final data = response.data;
    if (data is! List) return (jobs: const <CronJob>[], complete: false);
    final jobs = [for (final row in data) ?CronJob.fromJson(row)];
    return (jobs: jobs, complete: jobs.length == data.length);
  });

  Future<CronJob> getJob(String id, {String? profile}) => _guard(() async {
    final response = await _api.getCronJobApiCronJobsJobIdGet(
      jobId: id,
      profile: profile,
    );
    final job = CronJob.fromJson(response.data);
    if (job == null) throw const CronException('Unreadable job', status: 502);
    return job;
  });

  Future<CronJob> createJob(JobDraft draft, {String? profile}) =>
      _guard(() async {
        final response = await _api.createCronJobApiCronJobsPost(
          cronJobCreate: draft.toCreate(),
          profile: profile,
        );
        return _job(response.data);
      });

  /// Changes the fields named in [updates] and leaves the rest of the job as
  /// the server has it.
  Future<CronJob> updateJob(
    String id,
    Map<String, Object> updates, {
    String? profile,
  }) => _guard(() async {
    final response = await _api.updateCronJobApiCronJobsJobIdPut(
      jobId: id,
      cronJobUpdate: CronJobUpdate(updates: updates),
      profile: profile,
    );
    return _job(response.data);
  });

  /// The built-in blueprints and those of [profile]'s plugins.
  Future<List<Blueprint>> blueprints({String? profile}) => _guard(() async {
    final response = await _api.listCronBlueprintsApiCronBlueprintsGet(
      profile: profile,
    );
    final data = response.data;
    final rows = data is Map ? data['blueprints'] : null;
    if (rows is! List) return const <Blueprint>[];
    return [for (final row in rows) ?Blueprint.fromJson(row)];
  });

  /// Has the server fill the blueprint's slots and create the job.
  Future<CronJob> instantiate(
    String key,
    Map<String, Object> values, {
    String? profile,
  }) => _guard(() async {
    final response = await _api
        .instantiateBlueprintApiCronBlueprintsInstantiatePost(
          automationBlueprintInstantiate: AutomationBlueprintInstantiate(
            blueprint: key,
            values: values,
          ),
          profile: profile,
        );
    return _job(response.data);
  });

  static CronJob _job(Object? body) {
    final job = CronJob.fromJson(body);
    if (job == null) throw const CronException('Unreadable job', status: 502);
    return job;
  }

  Future<void> pause(String id, {String? profile}) => _guard(
    () =>
        _api.pauseCronJobApiCronJobsJobIdPausePost(jobId: id, profile: profile),
  );

  Future<void> resume(String id, {String? profile}) => _guard(
    () => _api.resumeCronJobApiCronJobsJobIdResumePost(
      jobId: id,
      profile: profile,
    ),
  );

  Future<void> trigger(String id, {String? profile}) => _guard(
    () => _api.triggerCronJobApiCronJobsJobIdTriggerPost(
      jobId: id,
      profile: profile,
    ),
  );

  /// Stops the job's live run, leaving its schedule as it is. A job with
  /// nothing in flight answers with `cancelled: false`.
  Future<RunCancel> cancelRun(String id, {String? profile}) => _guard(() async {
    final response = await _api.cancelCronJobApiCronJobsJobIdCancelPost(
      jobId: id,
      profile: profile,
    );
    return RunCancel.fromJson(response.data);
  });

  Future<void> delete(String id, {String? profile}) => _guard(
    () => _api.deleteCronJobApiCronJobsJobIdDelete(jobId: id, profile: profile),
  );

  Future<List<CronRun>> listRuns(
    String id, {
    String? profile,
    int limit = 20,
  }) => _guard(() async {
    final response = await _api.listCronJobRunsApiCronJobsJobIdRunsGet(
      jobId: id,
      profile: profile,
      limit: limit,
    );
    final data = response.data;
    final rows = data is Map ? data['runs'] : null;
    if (rows is! List) return const <CronRun>[];
    return [for (final row in rows) ?CronRun.fromJson(row)];
  });

  /// Where a job of [profile] can deliver: `local` and its gateway
  /// platforms.
  Future<List<DeliveryTarget>> deliveryTargets({String? profile}) =>
      _guard(() async {
        final response = await _api
            .getCronDeliveryTargetsApiCronDeliveryTargetsGet(profile: profile);
        final data = response.data;
        final rows = data is Map ? data['targets'] : null;
        if (rows is! List) return const <DeliveryTarget>[];
        return [for (final row in rows) ?DeliveryTarget.fromJson(row)];
      });
}
