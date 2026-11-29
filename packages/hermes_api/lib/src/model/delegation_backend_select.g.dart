// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'delegation_backend_select.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$DelegationBackendSelectCWProxy {
  DelegationBackendSelect backend(String backend);

  DelegationBackendSelect profile(String? profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `DelegationBackendSelect(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// DelegationBackendSelect(...).copyWith(id: 12, name: "My name")
  /// ```
  DelegationBackendSelect call({String backend, String? profile});
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfDelegationBackendSelect.copyWith(...)` or call `instanceOfDelegationBackendSelect.copyWith.fieldName(value)` for a single field.
class _$DelegationBackendSelectCWProxyImpl
    implements _$DelegationBackendSelectCWProxy {
  const _$DelegationBackendSelectCWProxyImpl(this._value);

  final DelegationBackendSelect _value;

  @override
  DelegationBackendSelect backend(String backend) => call(backend: backend);

  @override
  DelegationBackendSelect profile(String? profile) => call(profile: profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `DelegationBackendSelect(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// DelegationBackendSelect(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  DelegationBackendSelect call({
    Object? backend = const $CopyWithPlaceholder(),
    Object? profile = const $CopyWithPlaceholder(),
  }) {
    return DelegationBackendSelect(
      backend: backend == const $CopyWithPlaceholder() || backend == null
          ? _value.backend
          // ignore: cast_nullable_to_non_nullable
          : backend as String,
      profile: profile == const $CopyWithPlaceholder()
          ? _value.profile
          // ignore: cast_nullable_to_non_nullable
          : profile as String?,
    );
  }
}

extension $DelegationBackendSelectCopyWith on DelegationBackendSelect {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfDelegationBackendSelect.copyWith(...)` or `instanceOfDelegationBackendSelect.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$DelegationBackendSelectCWProxy get copyWith =>
      _$DelegationBackendSelectCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DelegationBackendSelect _$DelegationBackendSelectFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('DelegationBackendSelect', json, ($checkedConvert) {
  $checkKeys(json, requiredKeys: const ['backend']);
  final val = DelegationBackendSelect(
    backend: $checkedConvert('backend', (v) => v as String),
    profile: $checkedConvert('profile', (v) => v as String?),
  );
  return val;
});

Map<String, dynamic> _$DelegationBackendSelectToJson(
  DelegationBackendSelect instance,
) => <String, dynamic>{
  'backend': instance.backend,
  'profile': ?instance.profile,
};
