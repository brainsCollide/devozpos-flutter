import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/api/devoz_api.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/auth/token_payload.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/core/storage/session_store.dart';
import 'package:devoz_pos/core/utils/clock.dart';

sealed class AuthState {
  const AuthState();
}

/// No device token (yet). [message] explains a previous session ending.
final class AuthSignedOut extends AuthState {
  const AuthSignedOut({this.message});

  final String? message;
}

/// Owner authenticated in the provisioning flow; the device is not bound yet.
final class AuthOwnerSignedIn extends AuthState {
  const AuthOwnerSignedIn({required this.ownerEmail});

  final String ownerEmail;
}

/// A valid, unexpired device token is stored on this device.
final class AuthDeviceBound extends AuthState {
  const AuthDeviceBound(this.session);

  final DeviceSession session;
}

/// The stored device token expired or was rejected by the server.
final class AuthSessionExpired extends AuthState {
  const AuthSessionExpired(this.message);

  final String message;
}

/// Owns the provisioning flow and the persisted device session.
///
/// The owner token lives only in memory between "sign in" and "device
/// registered"; only the resulting device token is written to secure storage.
class AuthRepository {
  AuthRepository({
    required this.store,
    required this.api,
    required this.clock,
  });

  final SessionStore store;
  final DevozApi api;
  final Clock clock;

  String? _pendingOwnerToken;
  Uri? _pendingOrigin;
  String? _pendingOwnerEmail;

  String? get pendingOwnerEmail => _pendingOwnerEmail;

  Future<String?> savedBaseUrl() => store.readBaseUrl();

  Future<AuthState> restore() async {
    final session = await store.readSession();
    if (session == null) return const AuthSignedOut();

    final payload = TokenPayload.tryDecode(session.token);
    final matchesBinding = payload != null &&
        payload.isDevice &&
        payload.deviceId == session.deviceId &&
        payload.outletId == session.outletId &&
        payload.tenantId == session.tenantId;

    if (!matchesBinding) {
      await store.clearSession();
      return const AuthSessionExpired(
        'Data sesi perangkat tidak valid. Masuk dengan akun owner untuk mendaftarkan ulang perangkat.',
      );
    }
    if (payload.isExpiredAt(clock())) {
      await store.clearSession();
      return const AuthSessionExpired(
        'Sesi perangkat sudah berakhir. Masuk dengan akun owner untuk mendaftarkan ulang perangkat.',
      );
    }
    return AuthDeviceBound(session);
  }

  Future<AuthState> signInOwner({
    required Uri origin,
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final response = await api.login(origin: origin, email: normalizedEmail, password: password);
    final payload = TokenPayload.tryDecode(response.token);
    if (payload == null || !payload.isOwner || payload.isExpiredAt(clock())) {
      throw const SessionException('Token owner dari server tidak valid.');
    }

    await store.saveBaseUrl(origin.toString());
    _pendingOwnerToken = response.token;
    _pendingOrigin = origin;
    _pendingOwnerEmail = normalizedEmail;
    return AuthOwnerSignedIn(ownerEmail: normalizedEmail);
  }

  Future<List<OutletDto>> loadOutlets() async {
    final origin = _pendingOrigin;
    final token = _pendingOwnerToken;
    if (origin == null || token == null) {
      throw const SessionException('Sesi owner sudah berakhir. Silakan masuk lagi.');
    }
    return api.listOutlets(origin: origin, ownerToken: token);
  }

  Future<AuthDeviceBound> registerDevice({
    required OutletDto outlet,
    required String deviceName,
  }) async {
    final origin = _pendingOrigin;
    final token = _pendingOwnerToken;
    if (origin == null || token == null) {
      throw const SessionException('Sesi owner sudah berakhir. Silakan masuk lagi.');
    }

    final trimmedName = deviceName.trim();
    if (trimmedName.isEmpty) {
      throw const ValidationException('Nama perangkat wajib diisi.');
    }
    if (trimmedName.length > 80) {
      throw const ValidationException('Nama perangkat maksimal 80 karakter.');
    }

    final registration = await api.createDevice(
      origin: origin,
      ownerToken: token,
      outletId: outlet.id,
      name: trimmedName,
    );

    final payload = TokenPayload.tryDecode(registration.token);
    final validToken = payload != null &&
        payload.isDevice &&
        payload.deviceId == registration.id &&
        payload.outletId == outlet.id &&
        !payload.isExpiredAt(clock());
    if (!validToken) {
      throw const SessionException('Token perangkat dari server tidak valid.');
    }

    final session = DeviceSession(
      baseUrl: origin.toString(),
      token: registration.token,
      tenantId: payload.tenantId,
      deviceId: registration.id,
      outletId: outlet.id,
      deviceName: trimmedName,
      outletName: outlet.name,
      boundAt: clock(),
      expiresAt: payload.expiresAt,
    );
    await store.saveSession(session);
    _clearPending();
    return AuthDeviceBound(session);
  }

  /// Signs the device out locally. The server has no device logout endpoint
  /// (see API_INTEGRATION.md B-3); the device is deactivated from the owner
  /// dashboard if it must be revoked. Local data and the outbox are kept.
  Future<AuthSignedOut> signOut() async {
    await store.clearSession();
    _clearPending();
    return const AuthSignedOut();
  }

  Future<AuthSessionExpired> markSessionExpired(String message) async {
    await store.clearSession();
    _clearPending();
    return AuthSessionExpired(message);
  }

  Future<AuthSignedOut> expireProvisioning(String message) async {
    _clearPending();
    await store.clearSession();
    return AuthSignedOut(message: message);
  }

  void _clearPending() {
    _pendingOwnerToken = null;
    _pendingOrigin = null;
    _pendingOwnerEmail = null;
  }
}
