import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The AES keys the stored drafts are sealed with, one per account, kept in
/// the platform's secure storage rather than beside the ciphertext.
abstract interface class DraftKeys {
  Future<List<int>?> read(String account);
  Future<void> write(String account, List<int> key);
  Future<void> delete(String account);
}

/// The queue's protection settings, under their own namespace and names, so a
/// problem with one store's key never touches the other's rows.
class SecureDraftKeys implements DraftKeys {
  SecureDraftKeys({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(
              storageNamespace: 'hermes_drafts_v1',
              resetOnError: false,
            ),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.unlocked_this_device,
            ),
            mOptions: MacOsOptions(
              accessibility: KeychainAccessibility.unlocked_this_device,
              usesDataProtectionKeychain: !kDebugMode,
            ),
          );
  final FlutterSecureStorage _storage;

  String _name(String account) => 'hermes.draft.key.v1.$account';

  @override
  Future<List<int>?> read(String account) async {
    final raw = await _storage.read(key: _name(account));
    return raw == null ? null : base64Decode(raw);
  }

  @override
  Future<void> write(String account, List<int> key) =>
      _storage.write(key: _name(account), value: base64Encode(key));

  @override
  Future<void> delete(String account) => _storage.delete(key: _name(account));
}
