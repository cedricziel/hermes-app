// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'preferences_patch.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$PreferencesPatchCWProxy {
  PreferencesPatch values(Map<String, String?>? values);

  PreferencesPatch seed(bool? seed);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `PreferencesPatch(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// PreferencesPatch(...).copyWith(id: 12, name: "My name")
  /// ```
  PreferencesPatch call({Map<String, String?>? values, bool? seed});
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfPreferencesPatch.copyWith(...)` or call `instanceOfPreferencesPatch.copyWith.fieldName(value)` for a single field.
class _$PreferencesPatchCWProxyImpl implements _$PreferencesPatchCWProxy {
  const _$PreferencesPatchCWProxyImpl(this._value);

  final PreferencesPatch _value;

  @override
  PreferencesPatch values(Map<String, String?>? values) => call(values: values);

  @override
  PreferencesPatch seed(bool? seed) => call(seed: seed);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `PreferencesPatch(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// PreferencesPatch(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  PreferencesPatch call({
    Object? values = const $CopyWithPlaceholder(),
    Object? seed = const $CopyWithPlaceholder(),
  }) {
    return PreferencesPatch(
      values: values == const $CopyWithPlaceholder()
          ? _value.values
          // ignore: cast_nullable_to_non_nullable
          : values as Map<String, String?>?,
      seed: seed == const $CopyWithPlaceholder()
          ? _value.seed
          // ignore: cast_nullable_to_non_nullable
          : seed as bool?,
    );
  }
}

extension $PreferencesPatchCopyWith on PreferencesPatch {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfPreferencesPatch.copyWith(...)` or `instanceOfPreferencesPatch.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$PreferencesPatchCWProxy get copyWith => _$PreferencesPatchCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PreferencesPatch _$PreferencesPatchFromJson(Map<String, dynamic> json) =>
    $checkedCreate('PreferencesPatch', json, ($checkedConvert) {
      final val = PreferencesPatch(
        values: $checkedConvert(
          'values',
          (v) => (v as Map<String, dynamic>?)?.map(
            (k, e) => MapEntry(k, e as String?),
          ),
        ),
        seed: $checkedConvert('seed', (v) => v as bool? ?? false),
      );
      return val;
    });

Map<String, dynamic> _$PreferencesPatchToJson(PreferencesPatch instance) =>
    <String, dynamic>{'values': ?instance.values, 'seed': ?instance.seed};
