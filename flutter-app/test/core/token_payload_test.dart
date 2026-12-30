import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/auth/token_payload.dart';

import '../support/fixtures.dart';

void main() {
  // Payload produced by Node from { t, role:'device', o, d, exp }.
  const nodePayload =
      'eyJ0IjoiMTExMTExMTEtMTExMS00MTExLTgxMTEtMTExMTExMTExMTExIiwicm9sZSI6ImRldmljZSIsIm8iOiIyMjIyMjIyMi0yMjIyLTQyMjItODIyMi0yMjIyMjIyMjIyMjIiLCJkIjoiMzMzMzMzMzMtMzMzMy00MzMzLTgzMzMtMzMzMzMzMzMzMzMzIiwiZXhwIjoxODkzNDU2MDAwMDAwfQ';

  test('decodes the backend token payload (base64url, no padding)', () {
    final payload = TokenPayload.decode('$nodePayload.signature-part');

    expect(payload.tenantId, tenantId);
    expect(payload.role, 'device');
    expect(payload.isDevice, isTrue);
    expect(payload.isOwner, isFalse);
    expect(payload.outletId, outletId);
    expect(payload.deviceId, deviceId);
    expect(payload.expiresAt, DateTime.fromMillisecondsSinceEpoch(1893456000000, isUtc: true));
  });

  test('decodes owner payload fields', () {
    final payload = TokenPayload.decode(ownerToken(expiresAt: DateTime.utc(2027, 1, 6)));

    expect(payload.isOwner, isTrue);
    expect(payload.isDevice, isFalse);
    expect(payload.userId, isNotNull);
    expect(payload.tokenVersion, 1);
    expect(payload.outletId, isNull);
    expect(payload.deviceId, isNull);
  });

  test('expiry uses the embedded exp in UTC', () {
    final payload = TokenPayload.decode(deviceToken(expiresAt: DateTime.utc(2027, 1, 1)));

    expect(payload.isExpiredAt(DateTime.utc(2026, 12, 31, 23, 59)), isFalse);
    expect(payload.isExpiredAt(DateTime.utc(2027, 1, 1)), isTrue);
    expect(payload.isExpiredAt(DateTime.utc(2027, 1, 1, 0, 0, 1)), isTrue);
  });

  test('rejects malformed tokens', () {
    expect(TokenPayload.tryDecode(''), isNull);
    expect(TokenPayload.tryDecode('no-dot'), isNull);
    expect(TokenPayload.tryDecode('abc.'), isNull);
    expect(TokenPayload.tryDecode('bm90LWpzb24.signature'), isNull);
    expect(TokenPayload.tryDecode('${nodePayload.split('.').first}.x'), isNotNull);
    expect(() => TokenPayload.decode('bad'), throwsFormatException);
  });
}
