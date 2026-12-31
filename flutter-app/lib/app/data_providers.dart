import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/cashier_repository.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/core/database/local_summary_repository.dart';
import 'package:devoz_pos/core/sync/outbox_state.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';

/// Device id of the bound session, or null when no device is bound.
final currentDeviceIdProvider = Provider<String?>((ref) {
  final auth = ref.watch(authControllerProvider).value;
  return auth is AuthDeviceBound ? auth.session.deviceId : null;
});

final catalogOverviewProvider = StreamProvider<CatalogOverview>((ref) {
  return ref.watch(catalogRepositoryProvider).watchOverview();
});

final outletProvider = StreamProvider<CachedOutlet?>((ref) {
  return ref.watch(catalogRepositoryProvider).watchOutlet();
});

final subscriptionProvider = StreamProvider<CachedSubscription?>((ref) {
  return ref.watch(catalogRepositoryProvider).watchSubscription();
});

/// Today's summary from the local database only.
final todaySummaryProvider = StreamProvider<LocalDaySummary>((ref) {
  final now = ref.watch(clockProvider)();
  return ref.watch(localSummaryRepositoryProvider).watchTodaySummary(now);
});

final currentCashierProvider = StreamProvider<CashierInfo?>((ref) {
  return ref.watch(cashierRepositoryProvider).watchCurrent();
});

final openShiftProvider = StreamProvider<LocalShift?>((ref) {
  return ref.watch(cashierRepositoryProvider).watchOpenShift();
});

final latestSyncRunProvider = StreamProvider<SyncRunRow?>((ref) {
  return ref.watch(syncHistoryRepositoryProvider).watchLatest();
});

final recentSyncRunsProvider = StreamProvider<List<SyncRunRow>>((ref) {
  return ref.watch(syncHistoryRepositoryProvider).watchRecent(limit: 8);
});

final outboxCountsProvider = StreamProvider<OutboxCounts>((ref) {
  final deviceId = ref.watch(currentDeviceIdProvider);
  if (deviceId == null) return Stream.value(const OutboxCounts());
  return ref.watch(outboxRepositoryProvider).watchCounts(deviceId: deviceId);
});

final unsyncedOperationsProvider = StreamProvider<List<OutboxOperationRow>>((ref) {
  final deviceId = ref.watch(currentDeviceIdProvider);
  if (deviceId == null) return Stream.value(const <OutboxOperationRow>[]);
  return ref.watch(outboxRepositoryProvider).watchUnsynced(deviceId: deviceId);
});

final activeEmployeesProvider = StreamProvider<List<CachedEmployee>>((ref) {
  return ref.watch(catalogRepositoryProvider).watchActiveEmployees();
});
