import 'dart:async';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/api/devoz_api.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/auth/pin_verifier.dart';
import 'package:devoz_pos/core/network/network_monitor.dart';
import 'package:devoz_pos/core/storage/session_store.dart';
import 'package:devoz_pos/core/sync/sync_gateway.dart';

import 'fixtures.dart' show sampleCatalogSnapshot;

/// Controllable clock for deterministic sync/backoff tests.
class TestClock {
  TestClock(this._now);

  DateTime _now;

  DateTime call() => _now;

  void set(DateTime value) => _now = value;

  void advance(Duration duration) => _now = _now.add(duration);
}

class InMemorySessionStore implements SessionStore {
  InMemorySessionStore({this.baseUrl, this.session});

  String? baseUrl;
  DeviceSession? session;

  int clearCalls = 0;

  @override
  Future<String?> readBaseUrl() async => baseUrl;

  @override
  Future<void> saveBaseUrl(String value) async => baseUrl = value;

  @override
  Future<DeviceSession?> readSession() async => session;

  @override
  Future<void> saveSession(DeviceSession value) async => session = value;

  @override
  Future<void> clearSession() async {
    clearCalls++;
    session = null;
  }
}

class FakeNetworkMonitor implements NetworkMonitor {
  FakeNetworkMonitor({this.online = true});

  bool online;
  final StreamController<bool> _controller = StreamController<bool>.broadcast();

  int checkCalls = 0;

  bool get current => online;

  @override
  Future<bool> checkOnline() async {
    checkCalls++;
    return online;
  }

  @override
  Stream<bool> get changes => _controller.stream;

  void setOnline(bool value) {
    online = value;
    _controller.add(value);
  }

  Future<void> dispose() => _controller.close();
}

/// Fake transport for [SyncEngine]. Default push behaviour acknowledges every
/// operation as `applied`; override [onPush] to script any response.
class FakeSyncGateway implements SyncGateway {
  CatalogSnapshot? pullResult;
  Object? pullError;
  Future<PushResponse> Function(List<PushOperation> ops)? onPush;

  int pullCalls = 0;
  final List<List<PushOperation>> pushCalls = <List<PushOperation>>[];

  @override
  Future<CatalogSnapshot> pull({required Uri origin, required String deviceToken}) async {
    pullCalls++;
    final error = pullError;
    if (error != null) throw error;
    return pullResult ?? sampleCatalogSnapshot();
  }

  @override
  Future<PushResponse> push({
    required Uri origin,
    required String deviceToken,
    required List<PushOperation> ops,
  }) async {
    pushCalls.add(ops);
    final handler = onPush;
    if (handler != null) return handler(ops);
    return PushResponse(
      results: [
        for (final op in ops) PushResult(id: op.id, ok: true, status: 'applied'),
      ],
    );
  }

  List<PushOperation> get lastPushedOps => pushCalls.isEmpty ? const [] : pushCalls.last;
}

/// PIN verifier keyed by the stored hash instead of running scrypt.
class FakePinVerifier implements PinVerifier {
  FakePinVerifier(this.pinsByHash);

  final Map<String, String> pinsByHash;

  @override
  bool verify({required String pin, required String pinHash}) => pinsByHash[pinHash] == pin;
}

/// Scriptable [DevozApi] for repository, controller and widget tests.
class FakeDevozApi implements DevozApi {
  LoginResponse? loginResult;
  Object? loginError;
  int loginCalls = 0;
  Uri? lastLoginOrigin;
  String? lastLoginEmail;
  String? lastLoginPassword;

  List<OutletDto> outlets = const [];
  Object? outletsError;
  int outletsCalls = 0;
  String? lastOwnerTokenUsed;

  DeviceRegistrationDto? deviceResult;
  Object? deviceError;
  int createDeviceCalls = 0;
  String? lastDeviceName;
  String? lastDeviceOutletId;

  CatalogSnapshot? pullResult;
  Object? pullError;

  PushResponse? pushResult;
  Object? pushError;

  @override
  Future<LoginResponse> login({
    required Uri origin,
    required String email,
    required String password,
  }) async {
    loginCalls++;
    lastLoginOrigin = origin;
    lastLoginEmail = email;
    lastLoginPassword = password;
    final error = loginError;
    if (error != null) throw error;
    return loginResult ?? const LoginResponse(token: '');
  }

  @override
  Future<List<OutletDto>> listOutlets({required Uri origin, required String ownerToken}) async {
    outletsCalls++;
    lastOwnerTokenUsed = ownerToken;
    final error = outletsError;
    if (error != null) throw error;
    return outlets;
  }

  @override
  Future<DeviceRegistrationDto> createDevice({
    required Uri origin,
    required String ownerToken,
    required String outletId,
    required String name,
  }) async {
    createDeviceCalls++;
    lastOwnerTokenUsed = ownerToken;
    lastDeviceOutletId = outletId;
    lastDeviceName = name;
    final error = deviceError;
    if (error != null) throw error;
    return deviceResult ?? const DeviceRegistrationDto(id: '', token: '');
  }

  @override
  Future<CatalogSnapshot> syncPull({required Uri origin, required String deviceToken}) async {
    final error = pullError;
    if (error != null) throw error;
    return pullResult ?? sampleCatalogSnapshot();
  }

  @override
  Future<PushResponse> syncPush({
    required Uri origin,
    required String deviceToken,
    required List<PushOperation> ops,
  }) async {
    final error = pushError;
    if (error != null) throw error;
    return pushResult ?? const PushResponse(results: []);
  }
}
