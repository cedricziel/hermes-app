// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'plugin_auto_update_body.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$PluginAutoUpdateBodyCWProxy {
  PluginAutoUpdateBody enabled(bool enabled);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `PluginAutoUpdateBody(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// PluginAutoUpdateBody(...).copyWith(id: 12, name: "My name")
  /// ```
  PluginAutoUpdateBody call({bool enabled});
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfPluginAutoUpdateBody.copyWith(...)` or call `instanceOfPluginAutoUpdateBody.copyWith.fieldName(value)` for a single field.
class _$PluginAutoUpdateBodyCWProxyImpl
    implements _$PluginAutoUpdateBodyCWProxy {
  const _$PluginAutoUpdateBodyCWProxyImpl(this._value);

  final PluginAutoUpdateBody _value;

  @override
  PluginAutoUpdateBody enabled(bool enabled) => call(enabled: enabled);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `PluginAutoUpdateBody(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// PluginAutoUpdateBody(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  PluginAutoUpdateBody call({Object? enabled = const $CopyWithPlaceholder()}) {
    return PluginAutoUpdateBody(
      enabled: enabled == const $CopyWithPlaceholder() || enabled == null
          ? _value.enabled
          // ignore: cast_nullable_to_non_nullable
          : enabled as bool,
    );
  }
}

extension $PluginAutoUpdateBodyCopyWith on PluginAutoUpdateBody {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfPluginAutoUpdateBody.copyWith(...)` or `instanceOfPluginAutoUpdateBody.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$PluginAutoUpdateBodyCWProxy get copyWith =>
      _$PluginAutoUpdateBodyCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PluginAutoUpdateBody _$PluginAutoUpdateBodyFromJson(
  Map<String, dynamic> json,
) => $checkedCreate('PluginAutoUpdateBody', json, ($checkedConvert) {
  $checkKeys(json, requiredKeys: const ['enabled']);
  final val = PluginAutoUpdateBody(
    enabled: $checkedConvert('enabled', (v) => v as bool),
  );
  return val;
});

Map<String, dynamic> _$PluginAutoUpdateBodyToJson(
  PluginAutoUpdateBody instance,
) => <String, dynamic>{'enabled': instance.enabled};
