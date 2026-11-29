// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'start_body.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$StartBodyCWProxy {
  StartBody mode(String mode);

  StartBody publicUrl(String? publicUrl);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `StartBody(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// StartBody(...).copyWith(id: 12, name: "My name")
  /// ```
  StartBody call({String mode, String? publicUrl});
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfStartBody.copyWith(...)` or call `instanceOfStartBody.copyWith.fieldName(value)` for a single field.
class _$StartBodyCWProxyImpl implements _$StartBodyCWProxy {
  const _$StartBodyCWProxyImpl(this._value);

  final StartBody _value;

  @override
  StartBody mode(String mode) => call(mode: mode);

  @override
  StartBody publicUrl(String? publicUrl) => call(publicUrl: publicUrl);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `StartBody(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// StartBody(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  StartBody call({
    Object? mode = const $CopyWithPlaceholder(),
    Object? publicUrl = const $CopyWithPlaceholder(),
  }) {
    return StartBody(
      mode: mode == const $CopyWithPlaceholder() || mode == null
          ? _value.mode
          // ignore: cast_nullable_to_non_nullable
          : mode as String,
      publicUrl: publicUrl == const $CopyWithPlaceholder()
          ? _value.publicUrl
          // ignore: cast_nullable_to_non_nullable
          : publicUrl as String?,
    );
  }
}

extension $StartBodyCopyWith on StartBody {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfStartBody.copyWith(...)` or `instanceOfStartBody.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$StartBodyCWProxy get copyWith => _$StartBodyCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

StartBody _$StartBodyFromJson(Map<String, dynamic> json) =>
    $checkedCreate('StartBody', json, ($checkedConvert) {
      $checkKeys(json, requiredKeys: const ['mode']);
      final val = StartBody(
        mode: $checkedConvert('mode', (v) => v as String),
        publicUrl: $checkedConvert('public_url', (v) => v as String?),
      );
      return val;
    }, fieldKeyMap: const {'publicUrl': 'public_url'});

Map<String, dynamic> _$StartBodyToJson(StartBody instance) => <String, dynamic>{
  'mode': instance.mode,
  'public_url': ?instance.publicUrl,
};
