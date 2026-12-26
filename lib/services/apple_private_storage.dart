import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Only the application can open the Keychain items. Keep the install marker
/// outside Keychain so reinstalling does not restore an old login.
class ApplePrivateStorage extends LocalStorage {
  static const channel = MethodChannel('love.graceconnect/apple');
  static bool get enabled =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static const marker = 'grace.keychain.install.v1';
  static const privateKeys = [
    'session',
    'push_unregister_secret_v2',
    'push_registered_token_v2'
  ];
  final String legacyKey;
  ApplePrivateStorage(String url)
      : legacyKey = 'sb-${Uri.parse(url).host.split(".").first}-auth-token';

  static Future<String?> read(String key) =>
      channel.invokeMethod<String>('keychain.read', {'key': key});
  static Future<void> write(String key, String value) => channel
      .invokeMethod<void>('keychain.write', {'key': key, 'value': value});
  static Future<void> remove(String key) =>
      channel.invokeMethod<void>('keychain.delete', {'key': key});

  @override
  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(marker) != true) {
      for (final key in privateKeys) {
        await remove(key);
      }
      if (!await prefs.setBool(marker, true)) {
        throw StateError('Could not prepare device storage');
      }
    }
    for (final key in privateKeys) {
      final previous = key == 'session' ? legacyKey : key;
      final value = prefs.getString(previous);
      if (value == null || value.isEmpty) continue;
      if (await read(key) == null) {
        await write(key, value);
        if (await read(key) != value) {
          throw StateError('Storage migration could not be verified');
        }
      }
      if (!await prefs.remove(previous)) {
        throw StateError('Pending secure storage migration');
      }
    }
  }

  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<String?> accessToken() => read('session');
  @override
  Future<void> removePersistedSession() => remove('session');
  @override
  Future<void> persistSession(String persistSessionString) =>
      write('session', persistSessionString);
}
