import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/order_repository.dart';

/// Local orders of this device, newest first, with their sync status.
final ordersProvider = StreamProvider<List<OrderListEntry>>((ref) {
  final deviceId = ref.watch(currentDeviceIdProvider);
  if (deviceId == null) return Stream.value(const <OrderListEntry>[]);
  return ref.watch(orderRepositoryProvider).watchOrders(deviceId: deviceId);
});

final orderDetailProvider = StreamProvider.autoDispose.family<OrderDetail?, String>((ref, orderId) {
  return ref.watch(orderRepositoryProvider).watchOrderDetail(orderId);
});
