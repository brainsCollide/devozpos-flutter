import 'package:devoz_pos/core/errors/app_exception.dart';

abstract final class AppConfig {
  /// Optional build-time default server origin, e.g.
  /// `--dart-define=API_BASE_URL=https://pos.restoran.id`.
  static const String defaultApiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static const String apiPrefix = '/api/v1';

  static const Duration connectTimeout = Duration(seconds: 10);
  static const Duration receiveTimeout = Duration(seconds: 25);

  /// `POST sync/push` accepts at most 100 operations per request (backend rule).
  static const int outboxBatchSize = 100;
  static const int maxSyncAttempts = 8;

  static const Duration deviceTokenWarningWindow = Duration(days: 30);

  /// Parses user-typed server addresses into a clean origin
  /// (`scheme://host[:port]`, no trailing slash, no path).
  ///
  /// Only HTTPS is accepted, except for loopback/emulator hosts during local
  /// development (`localhost`, `127.0.0.1`, `10.0.2.2`).
  static Uri? parseServerOrigin(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;

    if (uri.path.isNotEmpty && uri.path != '/') return null;
    if (uri.hasQuery || uri.hasFragment) return null;
    if (uri.userInfo.isNotEmpty) return null;

    if (uri.scheme == 'http' && !_isLoopback(uri.host)) return null;
    if (uri.scheme == 'https' && uri.hasPort && uri.port == 80) return null;

    return Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null);
  }

  static bool _isLoopback(String host) {
    final lower = host.toLowerCase();
    return lower == 'localhost' || lower == '127.0.0.1' || lower == '10.0.2.2';
  }
}

/// Raised when the user typed an unusable server address.
class InvalidServerUrlException extends ValidationException {
  const InvalidServerUrlException()
      : super('Alamat server tidak valid. Gunakan alamat HTTPS, mis. https://pos.restoran.id');
}
