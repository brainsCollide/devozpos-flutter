import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';

final Uri _origin = Uri.parse('https://pos.example.id');

OutletDto _outlet() {
  final raw = sampleCatalogJson()['outlet'] as Map<String, dynamic>;
  return OutletDto.fromJson({...raw, 'name': 'Kopi Senja'});
}

void main() {
  late InMemorySessionStore store;
  late FakeDevozApi api;
  late TestClock clock;
  late AuthRepository repo;

  setUp(() {
    store = InMemorySessionStore();
    api = FakeDevozApi();
    clock = TestClock(fixedNow);
    repo = AuthRepository(store: store, api: api, clock: clock.call);
  });

  group('restore (offline session)', () {
    test('no stored session means signed out', () async {
      expect(await repo.restore(), isA<AuthSignedOut>());
    });

    test('a stored, unexpired device token restores without any network call', () async {
      final session = testSession();
      store.session = session;

      final state = await repo.restore();

      expect(state, isA<AuthDeviceBound>());
      expect((state as AuthDeviceBound).session.deviceId, deviceId);
      expect(store.clearCalls, 0);
    });

    test('an expired token clears the session and reports expiry', () async {
      final expired = fixedNow.subtract(const Duration(hours: 1));
      store.session = testSession(token: deviceToken(expiresAt: expired), expiresAt: expired);

      final state = await repo.restore();

      expect(state, isA<AuthSessionExpired>());
      expect((state as AuthSessionExpired).message, contains('Sesi perangkat sudah berakhir'));
      expect(store.session, isNull);
    });

    test('a token bound to another device or outlet is rejected', () async {
      store.session = testSession(token: deviceToken(device: otherDeviceId));

      final state = await repo.restore();

      expect(state, isA<AuthSessionExpired>());
      expect((state as AuthSessionExpired).message, contains('tidak valid'));
      expect(store.session, isNull);
    });

    test('a token with the wrong role or malformed content is rejected', () async {
      store.session = testSession(token: ownerToken());
      expect(await repo.restore(), isA<AuthSessionExpired>());
      expect(store.session, isNull);

      store.session = testSession(token: 'not-a-token');
      expect(await repo.restore(), isA<AuthSessionExpired>());
      expect(store.session, isNull);
    });
  });

  group('owner sign-in (provisioning)', () {
    test('logs in through the backend, remembers the server and keeps the owner token in memory only', () async {
      api.loginResult = LoginResponse(token: ownerToken());

      final state = await repo.signInOwner(origin: _origin, email: ' Owner@Example.ID ', password: 'rahasia123');

      expect(state, isA<AuthOwnerSignedIn>());
      expect((state as AuthOwnerSignedIn).ownerEmail, 'owner@example.id');
      expect(api.lastLoginEmail, 'owner@example.id');
      expect(api.lastLoginPassword, 'rahasia123');
      expect(api.lastLoginOrigin, _origin);
      expect(store.baseUrl, 'https://pos.example.id');
      expect(store.session, isNull, reason: 'owner tokens are never persisted');
      expect(repo.pendingOwnerEmail, 'owner@example.id');
    });

    test('rejects a non-owner or expired token from the server', () async {
      api.loginResult = LoginResponse(token: deviceToken());
      await expectLater(
        repo.signInOwner(origin: _origin, email: 'a@b.id', password: 'x'),
        throwsA(isA<SessionException>()),
      );

      final expired = fixedNow.subtract(const Duration(minutes: 1));
      api.loginResult = LoginResponse(token: ownerToken(expiresAt: expired));
      await expectLater(
        repo.signInOwner(origin: _origin, email: 'a@b.id', password: 'x'),
        throwsA(isA<SessionException>()),
      );
    });

    test('propagates backend errors (e.g. 401, 429) unchanged', () async {
      api.loginError = const ApiException(429, 'terlalu banyak percobaan, coba lagi 15 menit lagi');
      await expectLater(
        repo.signInOwner(origin: _origin, email: 'a@b.id', password: 'x'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 429)),
      );
    });

    test('loading outlets or registering a device requires a pending owner session', () async {
      await expectLater(repo.loadOutlets(), throwsA(isA<SessionException>()));
      await expectLater(
        repo.registerDevice(outlet: _outlet(), deviceName: 'Tablet'),
        throwsA(isA<SessionException>()),
      );
    });

    test('loadOutlets uses the owner token from memory', () async {
      api.loginResult = LoginResponse(token: ownerToken());
      api.outlets = [_outlet()];
      await repo.signInOwner(origin: _origin, email: 'owner@example.id', password: 'rahasia123');

      final outlets = await repo.loadOutlets();

      expect(outlets.single.name, 'Kopi Senja');
      expect(api.lastOwnerTokenUsed, api.loginResult!.token);
    });
  });

  group('device registration', () {
    setUp(() async {
      api.loginResult = LoginResponse(token: ownerToken());
      await repo.signInOwner(origin: _origin, email: 'owner@example.id', password: 'rahasia123');
    });

    test('stores the resulting device session securely and discards the owner token', () async {
      final token = deviceToken();
      api.deviceResult = DeviceRegistrationDto(id: deviceId, token: token);

      final state = await repo.registerDevice(outlet: _outlet(), deviceName: '  Tablet Kasir Depan ');

      expect(state, isA<AuthDeviceBound>());
      final session = state.session;
      expect(session.token, token);
      expect(session.deviceId, deviceId);
      expect(session.outletId, outletId);
      expect(session.tenantId, tenantId);
      expect(session.deviceName, 'Tablet Kasir Depan');
      expect(session.outletName, 'Kopi Senja');
      expect(session.baseUrl, 'https://pos.example.id');
      expect(session.boundAt, fixedNow);
      expect(session.expiresAt, fixedNow.add(const Duration(days: 300)));

      expect(api.lastDeviceName, 'Tablet Kasir Depan');
      expect(api.lastDeviceOutletId, outletId);
      expect(store.session?.token, token);
      expect(repo.pendingOwnerEmail, isNull);
      await expectLater(repo.loadOutlets(), throwsA(isA<SessionException>()));

      // The persisted session restores offline.
      final restored = await repo.restore();
      expect(restored, isA<AuthDeviceBound>());
    });

    test('validates the device name before calling the API', () async {
      await expectLater(
        repo.registerDevice(outlet: _outlet(), deviceName: '   '),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        repo.registerDevice(outlet: _outlet(), deviceName: 'x' * 81),
        throwsA(isA<ValidationException>()),
      );
      expect(api.createDeviceCalls, 0);
    });

    test('rejects a device token that does not match the registered device or outlet', () async {
      api.deviceResult = DeviceRegistrationDto(
        id: deviceId,
        token: deviceToken(outlet: '99999999-9999-4999-8999-999999999999'),
      );

      await expectLater(
        repo.registerDevice(outlet: _outlet(), deviceName: 'Tablet'),
        throwsA(isA<SessionException>()),
      );
      expect(store.session, isNull);
    });
  });

  group('session lifecycle', () {
    test('signOut clears the device session but keeps the server address', () async {
      store.baseUrl = 'https://pos.example.id';
      store.session = testSession();

      final state = await repo.signOut();

      expect(state, isA<AuthSignedOut>());
      expect(state.message, isNull);
      expect(store.session, isNull);
      expect(store.baseUrl, 'https://pos.example.id');
    });

    test('markSessionExpired clears the session and carries the message', () async {
      store.session = testSession();

      final state = await repo.markSessionExpired('perangkat dinonaktifkan');

      expect(state, isA<AuthSessionExpired>());
      expect(state.message, 'perangkat dinonaktifkan');
      expect(store.session, isNull);
    });

    test('expireProvisioning drops the pending owner token', () async {
      api.loginResult = LoginResponse(token: ownerToken());
      await repo.signInOwner(origin: _origin, email: 'owner@example.id', password: 'rahasia123');

      final state = await repo.expireProvisioning('Sesi owner berakhir. Silakan masuk lagi.');

      expect(state, isA<AuthSignedOut>());
      expect(state.message, 'Sesi owner berakhir. Silakan masuk lagi.');
      await expectLater(repo.loadOutlets(), throwsA(isA<SessionException>()));
    });
  });
}
