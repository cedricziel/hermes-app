// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'file_ticket_request.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$FileTicketRequestCWProxy {
  FileTicketRequest route(FileTicketRequestRouteEnum route);

  FileTicketRequest path(String path);

  FileTicketRequest profile(String? profile);

  FileTicketRequest sessionId(String? sessionId);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `FileTicketRequest(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// FileTicketRequest(...).copyWith(id: 12, name: "My name")
  /// ```
  FileTicketRequest call({
    FileTicketRequestRouteEnum route,
    String path,
    String? profile,
    String? sessionId,
  });
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfFileTicketRequest.copyWith(...)` or call `instanceOfFileTicketRequest.copyWith.fieldName(value)` for a single field.
class _$FileTicketRequestCWProxyImpl implements _$FileTicketRequestCWProxy {
  const _$FileTicketRequestCWProxyImpl(this._value);

  final FileTicketRequest _value;

  @override
  FileTicketRequest route(FileTicketRequestRouteEnum route) =>
      call(route: route);

  @override
  FileTicketRequest path(String path) => call(path: path);

  @override
  FileTicketRequest profile(String? profile) => call(profile: profile);

  @override
  FileTicketRequest sessionId(String? sessionId) => call(sessionId: sessionId);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `FileTicketRequest(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// FileTicketRequest(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  FileTicketRequest call({
    Object? route = const $CopyWithPlaceholder(),
    Object? path = const $CopyWithPlaceholder(),
    Object? profile = const $CopyWithPlaceholder(),
    Object? sessionId = const $CopyWithPlaceholder(),
  }) {
    return FileTicketRequest(
      route: route == const $CopyWithPlaceholder() || route == null
          ? _value.route
          // ignore: cast_nullable_to_non_nullable
          : route as FileTicketRequestRouteEnum,
      path: path == const $CopyWithPlaceholder() || path == null
          ? _value.path
          // ignore: cast_nullable_to_non_nullable
          : path as String,
      profile: profile == const $CopyWithPlaceholder()
          ? _value.profile
          // ignore: cast_nullable_to_non_nullable
          : profile as String?,
      sessionId: sessionId == const $CopyWithPlaceholder()
          ? _value.sessionId
          // ignore: cast_nullable_to_non_nullable
          : sessionId as String?,
    );
  }
}

extension $FileTicketRequestCopyWith on FileTicketRequest {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfFileTicketRequest.copyWith(...)` or `instanceOfFileTicketRequest.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$FileTicketRequestCWProxy get copyWith =>
      _$FileTicketRequestCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

FileTicketRequest _$FileTicketRequestFromJson(Map<String, dynamic> json) =>
    $checkedCreate('FileTicketRequest', json, ($checkedConvert) {
      $checkKeys(json, requiredKeys: const ['route', 'path']);
      final val = FileTicketRequest(
        route: $checkedConvert(
          'route',
          (v) => $enumDecode(
            _$FileTicketRequestRouteEnumEnumMap,
            v,
            unknownValue: FileTicketRequestRouteEnum.unknownDefaultOpenApi,
          ),
        ),
        path: $checkedConvert('path', (v) => v as String),
        profile: $checkedConvert('profile', (v) => v as String?),
        sessionId: $checkedConvert('session_id', (v) => v as String?),
      );
      return val;
    }, fieldKeyMap: const {'sessionId': 'session_id'});

Map<String, dynamic> _$FileTicketRequestToJson(FileTicketRequest instance) =>
    <String, dynamic>{
      'route': _$FileTicketRequestRouteEnumEnumMap[instance.route]!,
      'path': instance.path,
      'profile': ?instance.profile,
      'session_id': ?instance.sessionId,
    };

const _$FileTicketRequestRouteEnumEnumMap = {
  FileTicketRequestRouteEnum.download: 'download',
  FileTicketRequestRouteEnum.stream: 'stream',
  FileTicketRequestRouteEnum.unknownDefaultOpenApi: 'unknown_default_open_api',
};
