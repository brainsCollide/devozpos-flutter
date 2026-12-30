import 'package:devoz_pos/core/api/api_client.dart';
import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';

/// Typed access to the endpoints documented in `docs/API_INTEGRATION.md`.
///
/// Only existing backend routes are used:
/// - `POST auth/login` (owner)
/// - `GET outlets`, `POST devices` (owner)
/// - `GET sync/pull`, `POST sync/push` (device)
class DevozApi {
  DevozApi(this._client);

  final ApiClient _client;

  Future<LoginResponse> login({
    required Uri origin,
    required String email,
    required String password,
  }) async {
    final data = await _client.post(
      origin: origin,
      path: 'auth/login',
      body: {'email': email.trim().toLowerCase(), 'password': password},
    );
    return LoginResponse.fromJson(_expectMap(data));
  }

  Future<List<OutletDto>> listOutlets({
    required Uri origin,
    required String ownerToken,
  }) async {
    final data = await _client.get(origin: origin, path: 'outlets', bearerToken: ownerToken);
    final list = _expectList(data);
    return list.map((item) => OutletDto.fromJson(_expectMap(item))).toList(growable: false);
  }

  Future<DeviceRegistrationDto> createDevice({
    required Uri origin,
    required String ownerToken,
    required String outletId,
    required String name,
  }) async {
    final data = await _client.post(
      origin: origin,
      path: 'devices',
      bearerToken: ownerToken,
      body: {'outlet_id': outletId, 'name': name},
    );
    return DeviceRegistrationDto.fromJson(_expectMap(data));
  }

  Future<CatalogSnapshot> syncPull({
    required Uri origin,
    required String deviceToken,
  }) async {
    final data = await _client.get(origin: origin, path: 'sync/pull', bearerToken: deviceToken);
    return CatalogSnapshot.fromJson(_expectMap(data));
  }

  Future<PushResponse> syncPush({
    required Uri origin,
    required String deviceToken,
    required List<PushOperation> ops,
  }) async {
    final data = await _client.post(
      origin: origin,
      path: 'sync/push',
      bearerToken: deviceToken,
      body: {'ops': ops.map((op) => op.toJson()).toList(growable: false)},
    );
    return PushResponse.fromJson(_expectMap(data));
  }
}

Map<String, dynamic> _expectMap(Object? data) {
  if (data is Map<String, dynamic>) return data;
  if (data is Map) return Map<String, dynamic>.from(data);
  throw const ValidationException('Respons server tidak dikenali.');
}

List<dynamic> _expectList(Object? data) {
  if (data is List) return data;
  throw const ValidationException('Respons server tidak dikenali.');
}
