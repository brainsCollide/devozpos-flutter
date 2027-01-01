import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/core/api/api_client.dart';
import 'package:devoz_pos/core/api/devoz_api.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/auth/pin_verifier.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/cashier_repository.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/core/database/local_summary_repository.dart';
import 'package:devoz_pos/core/database/order_repository.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/database/sync_history_repository.dart';
import 'package:devoz_pos/core/network/network_monitor.dart';
import 'package:devoz_pos/core/storage/session_store.dart';
import 'package:devoz_pos/core/sync/sync_engine.dart';
import 'package:devoz_pos/core/sync/sync_gateway.dart';
import 'package:devoz_pos/core/utils/clock.dart';
import 'package:devoz_pos/core/utils/uuid_generator.dart';

/// Composition root. Every dependency is overridable in tests.
final clockProvider = Provider<Clock>((ref) => utcNow);

final uuidProvider = Provider<UuidGenerator>((ref) => const UuidV4Generator());

final sessionStoreProvider = Provider<SessionStore>((ref) => SecureSessionStore());

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final devozApiProvider = Provider<DevozApi>((ref) => DevozApi(ref.watch(apiClientProvider)));

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    store: ref.watch(sessionStoreProvider),
    api: ref.watch(devozApiProvider),
    clock: ref.watch(clockProvider),
  );
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase(driftDatabase(name: 'devoz_pos'));
  ref.onDispose(database.close);
  return database;
});

final outboxRepositoryProvider = Provider<OutboxRepository>((ref) {
  return OutboxRepository(
    ref.watch(appDatabaseProvider),
    uuids: ref.watch(uuidProvider),
    clock: ref.watch(clockProvider),
  );
});

final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  return CatalogRepository(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider));
});

final orderRepositoryProvider = Provider<OrderRepository>((ref) {
  return OrderRepository(
    ref.watch(appDatabaseProvider),
    catalog: ref.watch(catalogRepositoryProvider),
    outbox: ref.watch(outboxRepositoryProvider),
    uuids: ref.watch(uuidProvider),
    clock: ref.watch(clockProvider),
  );
});

final syncHistoryRepositoryProvider = Provider<SyncHistoryRepository>((ref) {
  return SyncHistoryRepository(ref.watch(appDatabaseProvider));
});

final localSummaryRepositoryProvider = Provider<LocalSummaryRepository>((ref) {
  return LocalSummaryRepository(ref.watch(appDatabaseProvider));
});

final cashierRepositoryProvider = Provider<CashierRepository>((ref) {
  return CashierRepository(ref.watch(appDatabaseProvider), clock: ref.watch(clockProvider));
});

final syncGatewayProvider = Provider<SyncGateway>((ref) {
  return DevozSyncGateway(ref.watch(devozApiProvider));
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  return SyncEngine(
    catalog: ref.watch(catalogRepositoryProvider),
    outbox: ref.watch(outboxRepositoryProvider),
    history: ref.watch(syncHistoryRepositoryProvider),
    gateway: ref.watch(syncGatewayProvider),
    clock: ref.watch(clockProvider),
  );
});

final networkMonitorProvider = Provider<NetworkMonitor>((ref) => ConnectivityNetworkMonitor());

/// Emits the current connectivity state immediately, then every change.
final networkStatusProvider = StreamProvider<bool>((ref) async* {
  final monitor = ref.watch(networkMonitorProvider);
  yield await monitor.checkOnline();
  yield* monitor.changes;
});

final pinVerifierProvider = Provider<PinVerifier>((ref) => const PinVerifier());
