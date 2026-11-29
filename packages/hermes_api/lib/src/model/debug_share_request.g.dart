// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'debug_share_request.dart';

// **************************************************************************
// CopyWithGenerator
// **************************************************************************

abstract class _$DebugShareRequestCWProxy {
  DebugShareRequest consent(bool? consent);

  DebugShareRequest redact(bool? redact);

  DebugShareRequest lines(int? lines);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `DebugShareRequest(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// DebugShareRequest(...).copyWith(id: 12, name: "My name")
  /// ```
  DebugShareRequest call({bool? consent, bool? redact, int? lines});
}

/// Callable proxy for `copyWith` functionality.
/// Use as `instanceOfDebugShareRequest.copyWith(...)` or call `instanceOfDebugShareRequest.copyWith.fieldName(value)` for a single field.
class _$DebugShareRequestCWProxyImpl implements _$DebugShareRequestCWProxy {
  const _$DebugShareRequestCWProxyImpl(this._value);

  final DebugShareRequest _value;

  @override
  DebugShareRequest consent(bool? consent) => call(consent: consent);

  @override
  DebugShareRequest redact(bool? redact) => call(redact: redact);

  @override
  DebugShareRequest lines(int? lines) => call(lines: lines);

  /// Creates a new instance with the provided field values.
  /// Omitted fields keep their values; explicit `null` clears nullable fields.
  /// The public API rejects `null` for non-nullable fields. To update a single field use `DebugShareRequest(...).copyWith.fieldName(value)`.
  ///
  /// Example:
  /// ```dart
  /// DebugShareRequest(...).copyWith(id: 12, name: "My name")
  /// ```
  @override
  DebugShareRequest call({
    Object? consent = const $CopyWithPlaceholder(),
    Object? redact = const $CopyWithPlaceholder(),
    Object? lines = const $CopyWithPlaceholder(),
  }) {
    return DebugShareRequest(
      consent: consent == const $CopyWithPlaceholder()
          ? _value.consent
          // ignore: cast_nullable_to_non_nullable
          : consent as bool?,
      redact: redact == const $CopyWithPlaceholder()
          ? _value.redact
          // ignore: cast_nullable_to_non_nullable
          : redact as bool?,
      lines: lines == const $CopyWithPlaceholder()
          ? _value.lines
          // ignore: cast_nullable_to_non_nullable
          : lines as int?,
    );
  }
}

extension $DebugShareRequestCopyWith on DebugShareRequest {
  /// Returns a callable class used to build a new instance with modified fields.
  /// Example: `instanceOfDebugShareRequest.copyWith(...)` or `instanceOfDebugShareRequest.copyWith.fieldName(...)`.
  // ignore: library_private_types_in_public_api
  _$DebugShareRequestCWProxy get copyWith =>
      _$DebugShareRequestCWProxyImpl(this);
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DebugShareRequest _$DebugShareRequestFromJson(Map<String, dynamic> json) =>
    $checkedCreate('DebugShareRequest', json, ($checkedConvert) {
      final val = DebugShareRequest(
        consent: $checkedConvert('consent', (v) => v as bool? ?? false),
        redact: $checkedConvert('redact', (v) => v as bool? ?? true),
        lines: $checkedConvert('lines', (v) => (v as num?)?.toInt() ?? 200),
      );
      return val;
    });

Map<String, dynamic> _$DebugShareRequestToJson(DebugShareRequest instance) =>
    <String, dynamic>{
      'consent': ?instance.consent,
      'redact': ?instance.redact,
      'lines': ?instance.lines,
    };
