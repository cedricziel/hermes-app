// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'delegation_profile_routes_update.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$DelegationProfileRoutesUpdateCWProxy {
  DelegationProfileRoutesUpdate profiles(List<Map<String, Object>> profiles);

  DelegationProfileRoutesUpdate default_(String? default_);

  DelegationProfileRoutesUpdate profile(String? profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `DelegationProfileRoutesUpdate(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// DelegationProfileRoutesUpdate(...).copyWith(id: 12, name: "My name")
  /// ```
  DelegationProfileRoutesUpdate call({
    List<Map<String, Object>> profiles,
    String? default_,
    String? profile,
  });
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfDelegationProfileRoutesUpdate.copyWith(...)` or call `instanceOfDelegationProfileRoutesUpdate.copyWith.fieldName(value)` for a single field.
class _$DelegationProfileRoutesUpdateCWProxyImpl
    implements _$DelegationProfileRoutesUpdateCWProxy {
  const _$DelegationProfileRoutesUpdateCWProxyImpl(this._value);

  final DelegationProfileRoutesUpdate _value;

  @override
  DelegationProfileRoutesUpdate profiles(List<Map<String, Object>> profiles) =>
      call(profiles: profiles);

  @override
  DelegationProfileRoutesUpdate default_(String? default_) =>
      call(default_: default_);

  @override
  DelegationProfileRoutesUpdate profile(String? profile) =>
      call(profile: profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `DelegationProfileRoutesUpdate(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// DelegationProfileRoutesUpdate(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  DelegationProfileRoutesUpdate call({
    Object? profiles = const $CopyWithPlaceholder(),
    Object? default_ = const $CopyWithPlaceholder(),
    Object? profile = const $CopyWithPlaceholder(),
  }) {
    return DelegationProfileRoutesUpdate(
      profiles: profiles == const $CopyWithPlaceholder() || profiles == null
          ? _value.profiles
          // ignore: cast_nullable_to_non_nullable
          : profiles as List<Map<String, Object>>,
      default_: default_ == const $CopyWithPlaceholder()
          ? _value.default_
          // ignore: cast_nullable_to_non_nullable
          : default_ as String?,
      profile: profile == const $CopyWithPlaceholder()
          ? _value.profile
          // ignore: cast_nullable_to_non_nullable
          : profile as String?,
    );
  }
}

extension $DelegationProfileRoutesUpdateCopyWith
    on DelegationProfileRoutesUpdate {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfDelegationProfileRoutesUpdate.copyWith(...)` or `instanceOfDelegationProfileRoutesUpdate.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$DelegationProfileRoutesUpdateCWProxy get copyWith =>
      _$DelegationProfileRoutesUpdateCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DelegationProfileRoutesUpdate _$DelegationProfileRoutesUpdateFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('DelegationProfileRoutesUpdate', json, ($checkedConvert) {
  $checkKeys(json, requiredKeys: const ['profiles']);
  final val = DelegationProfileRoutesUpdate(
    profiles: $checkedConvert(
      'profiles',
      (v) => (v as List<dynamic>)
          .map(
            (e) => (e as Map<String, dynamic>).map(
              (k, e) => MapEntry(k, e as Object),
            ),
          )
          .toList(),
    ),
    default_: $checkedConvert('default', (v) => v as String?),
    profile: $checkedConvert('profile', (v) => v as String?),
  );
  return val;
}, fieldKeyMap: const {'default_': 'default'});

Map<String, dynamic> _$DelegationProfileRoutesUpdateToJson(
  DelegationProfileRoutesUpdate instance,
) => <String, dynamic>{
  'profiles': instance.profiles,
  'default': ?instance.default_,
  'profile': ?instance.profile,
};
