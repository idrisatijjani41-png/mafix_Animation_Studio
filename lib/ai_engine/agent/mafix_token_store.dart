import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the private Cloudflare Worker token using Android Keystore-backed
/// secure storage. The token is never compiled into the APK.
class MafxTokenStore {
  MafxTokenStore._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'mafix_ai_worker_token_v1';

  static Future<String?> read() async {
    final value = await _storage.read(key: _key);
    final token = value?.trim();
    if (token == null || token.isEmpty) return null;
    return token;
  }

  static Future<void> write(String token) async {
    final value = token.trim();
    if (value.isEmpty) {
      throw ArgumentError('Worker token cannot be empty.');
    }
    await _storage.write(key: _key, value: value);
  }

  static Future<void> delete() => _storage.delete(key: _key);
}
