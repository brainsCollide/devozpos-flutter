import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/api/devoz_api.dart';

/// Transport boundary used by [SyncEngine]. Tests replace it with a fake.
abstract interface class SyncGateway {
  Future<CatalogSnapshot> pull({required Uri origin, required String deviceToken});

  Future<PushResponse> push({
    required Uri origin,
    required String deviceToken,
    required List<PushOperation> ops,
  });
}

class DevozSyncGateway implements SyncGateway {
  DevozSyncGateway(this._api);

  final DevozApi _api;

  @override
  Future<CatalogSnapshot> pull({required Uri origin, required String deviceToken}) {
    return _api.syncPull(origin: origin, deviceToken: deviceToken);
  }

  @override
  Future<PushResponse> push({
    required Uri origin,
    required String deviceToken,
    required List<PushOperation> ops,
  }) {
    return _api.syncPush(origin: origin, deviceToken: deviceToken, ops: ops);
  }
}
