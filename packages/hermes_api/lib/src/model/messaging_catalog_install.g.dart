// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'messaging_catalog_install.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$MessagingCatalogInstallCWProxy {
  MessagingCatalogInstall profile(String? profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `MessagingCatalogInstall(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// MessagingCatalogInstall(...).copyWith(id: 12, name: "My name")
  /// ```
  MessagingCatalogInstall call({String? profile});
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfMessagingCatalogInstall.copyWith(...)` or call `instanceOfMessagingCatalogInstall.copyWith.fieldName(value)` for a single field.
class _$MessagingCatalogInstallCWProxyImpl
    implements _$MessagingCatalogInstallCWProxy {
  const _$MessagingCatalogInstallCWProxyImpl(this._value);

  final MessagingCatalogInstall _value;

  @override
  MessagingCatalogInstall profile(String? profile) => call(profile: profile);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `MessagingCatalogInstall(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// MessagingCatalogInstall(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  MessagingCatalogInstall call({
    Object? profile = const $CopyWithPlaceholder(),
  }) {
    return MessagingCatalogInstall(
      profile: profile == const $CopyWithPlaceholder()
          ? _value.profile
          // ignore: cast_nullable_to_non_nullable
          : profile as String?,
    );
  }
}

extension $MessagingCatalogInstallCopyWith on MessagingCatalogInstall {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfMessagingCatalogInstall.copyWith(...)` or `instanceOfMessagingCatalogInstall.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$MessagingCatalogInstallCWProxy get copyWith =>
      _$MessagingCatalogInstallCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MessagingCatalogInstall _$MessagingCatalogInstallFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('MessagingCatalogInstall', json, ($checkedConvert) {
  final val = MessagingCatalogInstall(
    profile: $checkedConvert('profile', (v) => v as String?),
  );
  return val;
});

Map<String, dynamic> _$MessagingCatalogInstallToJson(
  MessagingCatalogInstall instance,
) => <String, dynamic>{'profile': ?instance.profile};
