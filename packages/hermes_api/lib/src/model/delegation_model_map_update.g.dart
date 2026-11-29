// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'delegation_model_map_update.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$DelegationModelMapUpdateCWProxy {
  DelegationModelMapUpdate options(List<Map<String, Object>> options);

  DelegationModelMapUpdate default_(String? default_);

  DelegationModelMapUpdate profile(String? profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `DelegationModelMapUpdate(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// DelegationModelMapUpdate(...).copyWith(id: 12, name: "My name")
  /// ```
  DelegationModelMapUpdate call({
    List<Map<String, Object>> options,
    String? default_,
    String? profile,
  });
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfDelegationModelMapUpdate.copyWith(...)` or call `instanceOfDelegationModelMapUpdate.copyWith.fieldName(value)` for a single field.
class _$DelegationModelMapUpdateCWProxyImpl
    implements _$DelegationModelMapUpdateCWProxy {
  const _$DelegationModelMapUpdateCWProxyImpl(this._value);

  final DelegationModelMapUpdate _value;

  @override
  DelegationModelMapUpdate options(List<Map<String, Object>> options) =>
      call(options: options);

  @override
  DelegationModelMapUpdate default_(String? default_) =>
      call(default_: default_);

  @override
  DelegationModelMapUpdate profile(String? profile) => call(profile: profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `DelegationModelMapUpdate(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// DelegationModelMapUpdate(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  DelegationModelMapUpdate call({
    Object? options = const $CopyWithPlaceholder(),
    Object? default_ = const $CopyWithPlaceholder(),
    Object? profile = const $CopyWithPlaceholder(),
  }) {
    return DelegationModelMapUpdate(
      options: options == const $CopyWithPlaceholder() || options == null
          ? _value.options
          // ignore: cast_nullable_to_non_nullable
          : options as List<Map<String, Object>>,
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

extension $DelegationModelMapUpdateCopyWith on DelegationModelMapUpdate {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfDelegationModelMapUpdate.copyWith(...)` or `instanceOfDelegationModelMapUpdate.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$DelegationModelMapUpdateCWProxy get copyWith =>
      _$DelegationModelMapUpdateCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DelegationModelMapUpdate _$DelegationModelMapUpdateFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('DelegationModelMapUpdate', json, ($checkedConvert) {
  $checkKeys(json, requiredKeys: const ['options']);
  final val = DelegationModelMapUpdate(
    options: $checkedConvert(
      'options',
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

Map<String, dynamic> _$DelegationModelMapUpdateToJson(
  DelegationModelMapUpdate instance,
) => <String, dynamic>{
  'options': instance.options,
  'default': ?instance.default_,
  'profile': ?instance.profile,
};
