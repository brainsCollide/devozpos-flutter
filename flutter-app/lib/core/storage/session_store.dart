import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';

/// Persists the server address and the bound device session.
abstract interface class SessionStore {
  Future<String?> readBaseUrl();

  Future<void> saveBaseUrl(String baseUrl);

  Future<DeviceSession?> readSession();

  Future<void> saveSession(DeviceSession session);

  Future<void> clearSession();
}

/// Android Keystore-backed storage (`flutter_secure_storage`).
class SecureSessionStore implements SessionStore {
  SecureSessionStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  static const String _baseUrlKey = 'devoz.base_url';
  static const String _sessionKey = 'devoz.device_session.v1';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readBaseUrl() => _guard(() => _storage.read(key: _baseUrlKey));

  @override
  Future<void> saveBaseUrl(String baseUrl) => _guard(() => _storage.write(key: _baseUrlKey, value: baseUrl));

  @override
  Future<DeviceSession?> readSession() async {
    final raw = await _guard(() => _storage.read(key: _sessionKey));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return DeviceSession.fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      // A corrupt blob is treated as "no session"; the owner can re-bind.
      return null;
    }
  }

  @override
  Future<void> saveSession(DeviceSession session) {
    return _guard(() => _storage.write(key: _sessionKey, value: jsonEncode(session.toJson())));
  }

  @override
  Future<void> clearSession() => _guard(() => _storage.delete(key: _sessionKey));

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (error) {
      throw StorageException('Penyimpanan aman perangkat gagal diakses (${error.code}).');
    }
  }
}
