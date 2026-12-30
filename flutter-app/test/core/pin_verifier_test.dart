import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/auth/pin_verifier.dart';

import '../support/fixtures.dart';

void main() {
  const verifier = PinVerifier();

  group('PinVerifier (scrypt compatible with the backend)', () {
    test('accepts the PIN that matches the Node scrypt vector', () {
      expect(verifier.verify(pin: '1234', pinHash: pin1234Hash), isTrue);
      expect(verifier.verify(pin: '999999', pinHash: pin999999Hash), isTrue);
    });

    test('rejects a wrong PIN', () {
      expect(verifier.verify(pin: '4321', pinHash: pin1234Hash), isFalse);
      expect(verifier.verify(pin: '12345', pinHash: pin1234Hash), isFalse);
      expect(verifier.verify(pin: '', pinHash: pin1234Hash), isFalse);
    });

    test('rejects malformed or empty hashes without throwing', () {
      expect(verifier.verify(pin: '1234', pinHash: ''), isFalse);
      expect(verifier.verify(pin: '1234', pinHash: 'no-separator'), isFalse);
      expect(verifier.verify(pin: '1234', pinHash: 'salt:not-hex'), isFalse);
      expect(verifier.verify(pin: '1234', pinHash: ':${'0' * 64}'), isFalse);
      expect(verifier.verify(pin: '1234', pinHash: '$testSalt:${'0' * 63}'), isFalse);
    });

    test('accepts uppercase hex in the derived key', () {
      final uppercaseKey = '$testSalt:${pin1234Hash.split(':')[1].toUpperCase()}';
      expect(verifier.verify(pin: '1234', pinHash: uppercaseKey), isTrue);
    });
  });

  group('constantTimeEquals', () {
    test('compares values and lengths', () {
      expect(constantTimeEquals('abc', 'abc'), isTrue);
      expect(constantTimeEquals('abc', 'abd'), isFalse);
      expect(constantTimeEquals('abc', 'ab'), isFalse);
    });
  });
}
