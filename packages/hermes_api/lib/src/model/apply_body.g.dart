// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'apply_body.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$ApplyBodyCWProxy {
  ApplyBody address(String? address);

  ApplyBody keepWebappAddress(bool? keepWebappAddress);

  ApplyBody forceInterrupt(bool? forceInterrupt);

  ApplyBody expect(String? expect);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `ApplyBody(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// ApplyBody(...).copyWith(id: 12, name: "My name")
  /// ```
  ApplyBody call({
    String? address,
    bool? keepWebappAddress,
    bool? forceInterrupt,
    String? expect,
  });
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfApplyBody.copyWith(...)` or call `instanceOfApplyBody.copyWith.fieldName(value)` for a single field.
class _$ApplyBodyCWProxyImpl implements _$ApplyBodyCWProxy {
  const _$ApplyBodyCWProxyImpl(this._value);

  final ApplyBody _value;

  @override
  ApplyBody address(String? address) => call(address: address);

  @override
  ApplyBody keepWebappAddress(bool? keepWebappAddress) =>
      call(keepWebappAddress: keepWebappAddress);

  @override
  ApplyBody forceInterrupt(bool? forceInterrupt) =>
      call(forceInterrupt: forceInterrupt);

  @override
  ApplyBody expect(String? expect) => call(expect: expect);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `ApplyBody(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// ApplyBody(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  ApplyBody call({
    Object? address = const $CopyWithPlaceholder(),
    Object? keepWebappAddress = const $CopyWithPlaceholder(),
    Object? forceInterrupt = const $CopyWithPlaceholder(),
    Object? expect = const $CopyWithPlaceholder(),
  }) {
    return ApplyBody(
      address: address == const $CopyWithPlaceholder()
          ? _value.address
          // ignore: cast_nullable_to_non_nullable
          : address as String?,
      keepWebappAddress: keepWebappAddress == const $CopyWithPlaceholder()
          ? _value.keepWebappAddress
          // ignore: cast_nullable_to_non_nullable
          : keepWebappAddress as bool?,
      forceInterrupt: forceInterrupt == const $CopyWithPlaceholder()
          ? _value.forceInterrupt
          // ignore: cast_nullable_to_non_nullable
          : forceInterrupt as bool?,
      expect: expect == const $CopyWithPlaceholder()
          ? _value.expect
          // ignore: cast_nullable_to_non_nullable
          : expect as String?,
    );
  }
}

extension $ApplyBodyCopyWith on ApplyBody {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfApplyBody.copyWith(...)` or `instanceOfApplyBody.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$ApplyBodyCWProxy get copyWith => _$ApplyBodyCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ApplyBody _$ApplyBodyFromJson(Map<String, dynamic> json) => $checkedCreate(
  'ApplyBody',
  json,
  ($checkedConvert) {
    final val = ApplyBody(
      address: $checkedConvert('address', (v) => v as String?),
      keepWebappAddress: $checkedConvert(
        'keep_webapp_address',
        (v) => v as bool? ?? false,
      ),
      forceInterrupt: $checkedConvert(
        'force_interrupt',
        (v) => v as bool? ?? false,
      ),
      expect: $checkedConvert('expect', (v) => v as String?),
    );
    return val;
  },
  fieldKeyMap: const {
    'keepWebappAddress': 'keep_webapp_address',
    'forceInterrupt': 'force_interrupt',
  },
);

Map<String, dynamic> _$ApplyBodyToJson(ApplyBody instance) => <String, dynamic>{
  'address': ?instance.address,
  'keep_webapp_address': ?instance.keepWebappAddress,
  'force_interrupt': ?instance.forceInterrupt,
  'expect': ?instance.expect,
};
