import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/scrypt.dart';

/// Verifies a cashier PIN against the `pin_hash` delivered by `sync/pull`.
///
/// The backend hashes with Node's `scryptSync(pin, saltString, 32)` — default
/// cost N=16384, blockSize r=8, parallelism p=1 — and stores
/// `"<salt>:<derived key hex>"`. The PIN itself is never stored by the app.
class PinVerifier {
  const PinVerifier();

  static const int _cost = 16384;
  static const int _blockSize = 8;
  static const int _parallelism = 1;
  static const int _keyLength = 32;

  static final RegExp _hex64 = RegExp(r'^[0-9a-f]{64}$');

  bool verify({required String pin, required String pinHash}) {
    final separator = pinHash.indexOf(':');
    if (separator <= 0 || separator == pinHash.length - 1) return false;

    final saltString = pinHash.substring(0, separator);
    final expectedHex = pinHash.substring(separator + 1).toLowerCase();
    if (!_hex64.hasMatch(expectedHex)) return false;

    final derivator = Scrypt()
      ..init(ScryptParameters(
        _cost,
        _blockSize,
        _parallelism,
        _keyLength,
        Uint8List.fromList(utf8.encode(saltString)),
      ));
    final derived = derivator.process(Uint8List.fromList(utf8.encode(pin)));

    final buffer = StringBuffer();
    for (final byte in derived) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return constantTimeEquals(buffer.toString(), expectedHex);
  }
}

/// Compares two strings without an early exit on the first difference.
bool constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}
