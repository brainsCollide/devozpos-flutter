import 'dart:convert';

/// Read-only view of the backend token payload (`lib/auth.ts`):
/// `base64url(JSON).base64url(HMAC)` with
/// `{ t: tenantId, role, u?, v?, o?, d?, exp }` (exp in epoch milliseconds).
///
/// The payload is trusted only for display and local expiry checks; the server
/// verifies the signature on every request.
class TokenPayload {
  const TokenPayload({
    required this.tenantId,
    required this.role,
    required this.expiresAt,
    this.userId,
    this.outletId,
    this.deviceId,
    this.tokenVersion,
  });

  final String tenantId;
  final String role;
  final DateTime expiresAt;
  final String? userId;
  final String? outletId;
  final String? deviceId;
  final int? tokenVersion;

  bool get isDevice => role == 'device';
  bool get isOwner => role == 'owner';

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now.toUtc());

  /// Decodes the first segment without verifying the signature.
  /// Throws [FormatException] when the token is malformed.
  static TokenPayload decode(String token) {
    final dot = token.indexOf('.');
    if (dot <= 0 || dot == token.length - 1) {
      throw const FormatException('Token tidak memiliki format yang benar.');
    }
    final segment = token.substring(0, dot);
    final normalized = base64Url.normalize(segment);
    final decoded = jsonDecode(utf8.decode(base64Url.decode(normalized)));
    if (decoded is! Map) throw const FormatException('Isi token tidak valid.');

    final tenantId = decoded['t'];
    final role = decoded['role'];
    final exp = decoded['exp'];
    if (tenantId is! String || tenantId.isEmpty || role is! String || exp is! num) {
      throw const FormatException('Isi token tidak lengkap.');
    }

    return TokenPayload(
      tenantId: tenantId,
      role: role,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(exp.toInt(), isUtc: true),
      userId: decoded['u'] is String ? decoded['u'] as String : null,
      outletId: decoded['o'] is String ? decoded['o'] as String : null,
      deviceId: decoded['d'] is String ? decoded['d'] as String : null,
      tokenVersion: decoded['v'] is num ? (decoded['v'] as num).toInt() : null,
    );
  }

  static TokenPayload? tryDecode(String token) {
    try {
      return decode(token);
    } on FormatException {
      return null;
    }
  }
}
