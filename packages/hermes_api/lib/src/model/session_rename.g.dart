// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'session_rename.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$SessionRenameCWProxy {
  SessionRename requestId(String? requestId);

  SessionRename expectedRevision(int? expectedRevision);

  SessionRename expectedGeneration(int? expectedGeneration);

  SessionRename title(String? title);

  SessionRename archived(bool? archived);

  SessionRename hidden(bool? hidden);

  SessionRename pinned(bool? pinned);

  SessionRename unread(bool? unread);

  SessionRename profile(String? profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `SessionRename(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// SessionRename(...).copyWith(id: 12, name: "My name")
  /// ```
  SessionRename call({
    String? requestId,
    int? expectedRevision,
    int? expectedGeneration,
    String? title,
    bool? archived,
    bool? hidden,
    bool? pinned,
    bool? unread,
    String? profile,
  });
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfSessionRename.copyWith(...)` or call `instanceOfSessionRename.copyWith.fieldName(value)` for a single field.
class _$SessionRenameCWProxyImpl implements _$SessionRenameCWProxy {
  const _$SessionRenameCWProxyImpl(this._value);

  final SessionRename _value;

  @override
  SessionRename requestId(String? requestId) => call(requestId: requestId);

  @override
  SessionRename expectedRevision(int? expectedRevision) =>
      call(expectedRevision: expectedRevision);

  @override
  SessionRename expectedGeneration(int? expectedGeneration) =>
      call(expectedGeneration: expectedGeneration);

  @override
  SessionRename title(String? title) => call(title: title);

  @override
  SessionRename archived(bool? archived) => call(archived: archived);

  @override
  SessionRename hidden(bool? hidden) => call(hidden: hidden);

  @override
  SessionRename pinned(bool? pinned) => call(pinned: pinned);

  @override
  SessionRename unread(bool? unread) => call(unread: unread);

  @override
  SessionRename profile(String? profile) => call(profile: profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `SessionRename(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// SessionRename(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  SessionRename call({
    Object? requestId = const $CopyWithPlaceholder(),
    Object? expectedRevision = const $CopyWithPlaceholder(),
    Object? expectedGeneration = const $CopyWithPlaceholder(),
    Object? title = const $CopyWithPlaceholder(),
    Object? archived = const $CopyWithPlaceholder(),
    Object? hidden = const $CopyWithPlaceholder(),
    Object? pinned = const $CopyWithPlaceholder(),
    Object? unread = const $CopyWithPlaceholder(),
    Object? profile = const $CopyWithPlaceholder(),
  }) {
    return SessionRename(
      requestId: requestId == const $CopyWithPlaceholder()
          ? _value.requestId
          // ignore: cast_nullable_to_non_nullable
          : requestId as String?,
      expectedRevision: expectedRevision == const $CopyWithPlaceholder()
          ? _value.expectedRevision
          // ignore: cast_nullable_to_non_nullable
          : expectedRevision as int?,
      expectedGeneration: expectedGeneration == const $CopyWithPlaceholder()
          ? _value.expectedGeneration
          // ignore: cast_nullable_to_non_nullable
          : expectedGeneration as int?,
      title: title == const $CopyWithPlaceholder()
          ? _value.title
          // ignore: cast_nullable_to_non_nullable
          : title as String?,
      archived: archived == const $CopyWithPlaceholder()
          ? _value.archived
          // ignore: cast_nullable_to_non_nullable
          : archived as bool?,
      hidden: hidden == const $CopyWithPlaceholder()
          ? _value.hidden
          // ignore: cast_nullable_to_non_nullable
          : hidden as bool?,
      pinned: pinned == const $CopyWithPlaceholder()
          ? _value.pinned
          // ignore: cast_nullable_to_non_nullable
          : pinned as bool?,
      unread: unread == const $CopyWithPlaceholder()
          ? _value.unread
          // ignore: cast_nullable_to_non_nullable
          : unread as bool?,
      profile: profile == const $CopyWithPlaceholder()
          ? _value.profile
          // ignore: cast_nullable_to_non_nullable
          : profile as String?,
    );
  }
}

extension $SessionRenameCopyWith on SessionRename {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfSessionRename.copyWith(...)` or `instanceOfSessionRename.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$SessionRenameCWProxy get copyWith => _$SessionRenameCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SessionRename _$SessionRenameFromJson(Map<String, dynamic> json) =>
    $checkedCreate(
      'SessionRename',
      json,
      ($checkedConvert) {
        final val = SessionRename(
          requestId: $checkedConvert('request_id', (v) => v as String?),
          expectedRevision: $checkedConvert(
            'expected_revision',
            (v) => (v as num?)?.toInt(),
          ),
          expectedGeneration: $checkedConvert(
            'expected_generation',
            (v) => (v as num?)?.toInt(),
          ),
          title: $checkedConvert('title', (v) => v as String?),
          archived: $checkedConvert('archived', (v) => v as bool?),
          hidden: $checkedConvert('hidden', (v) => v as bool?),
          pinned: $checkedConvert('pinned', (v) => v as bool?),
          unread: $checkedConvert('unread', (v) => v as bool?),
          profile: $checkedConvert('profile', (v) => v as String?),
        );
        return val;
      },
      fieldKeyMap: const {
        'requestId': 'request_id',
        'expectedRevision': 'expected_revision',
        'expectedGeneration': 'expected_generation',
      },
    );

Map<String, dynamic> _$SessionRenameToJson(SessionRename instance) =>
    <String, dynamic>{
      'request_id': ?instance.requestId,
      'expected_revision': ?instance.expectedRevision,
      'expected_generation': ?instance.expectedGeneration,
      'title': ?instance.title,
      'archived': ?instance.archived,
      'hidden': ?instance.hidden,
      'pinned': ?instance.pinned,
      'unread': ?instance.unread,
      'profile': ?instance.profile,
    };
