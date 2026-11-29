// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'skill_lock.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$SkillLockCWProxy {
  SkillLock name(String name);

  SkillLock locked(bool locked);

  SkillLock profile(String? profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `SkillLock(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// SkillLock(...).copyWith(id: 12, name: "My name")
  /// ```
  SkillLock call({String name, bool locked, String? profile});
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfSkillLock.copyWith(...)` or call `instanceOfSkillLock.copyWith.fieldName(value)` for a single field.
class _$SkillLockCWProxyImpl implements _$SkillLockCWProxy {
  const _$SkillLockCWProxyImpl(this._value);

  final SkillLock _value;

  @override
  SkillLock name(String name) => call(name: name);

  @override
  SkillLock locked(bool locked) => call(locked: locked);

  @override
  SkillLock profile(String? profile) => call(profile: profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `SkillLock(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// SkillLock(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  SkillLock call({
    Object? name = const $CopyWithPlaceholder(),
    Object? locked = const $CopyWithPlaceholder(),
    Object? profile = const $CopyWithPlaceholder(),
  }) {
    return SkillLock(
      name: name == const $CopyWithPlaceholder() || name == null
          ? _value.name
          // ignore: cast_nullable_to_non_nullable
          : name as String,
      locked: locked == const $CopyWithPlaceholder() || locked == null
          ? _value.locked
          // ignore: cast_nullable_to_non_nullable
          : locked as bool,
      profile: profile == const $CopyWithPlaceholder()
          ? _value.profile
          // ignore: cast_nullable_to_non_nullable
          : profile as String?,
    );
  }
}

extension $SkillLockCopyWith on SkillLock {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfSkillLock.copyWith(...)` or `instanceOfSkillLock.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$SkillLockCWProxy get copyWith => _$SkillLockCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SkillLock _$SkillLockFromJson(Map<String, dynamic> json) =>
    $checkedCreate('SkillLock', json, ($checkedConvert) {
      $checkKeys(json, requiredKeys: const ['name', 'locked']);
      final val = SkillLock(
        name: $checkedConvert('name', (v) => v as String),
        locked: $checkedConvert('locked', (v) => v as bool),
        profile: $checkedConvert('profile', (v) => v as String?),
      );
      return val;
    });

Map<String, dynamic> _$SkillLockToJson(SkillLock instance) => <String, dynamic>{
  'name': instance.name,
  'locked': instance.locked,
  'profile': ?instance.profile,
};
