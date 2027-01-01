import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/order_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/cart/application/cart_controller.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';

class CheckoutState {
  const CheckoutState({
    required this.draftOrderId,
    this.orderType = OrderType.dineIn,
    this.tableId,
    this.submitting = false,
    this.issues = const [],
    this.errorMessage,
    this.placedOrderId,
  });

  /// Idempotency key for the order being built. Generated once per checkout
  /// draft and reused for every retry of the same draft; replaced only after
  /// the order was stored.
  final String draftOrderId;
  final OrderType orderType;
  final String? tableId;
  final bool submitting;
  final List<OrderIssue> issues;
  final String? errorMessage;

  /// Set once after a successful save; the screen consumes it and navigates.
  final String? placedOrderId;

  CheckoutState copyWith({
    OrderType? orderType,
    String? tableId,
    bool clearTable = false,
    bool? submitting,
    List<OrderIssue>? issues,
    String? errorMessage,
    bool clearError = false,
    String? placedOrderId,
    bool clearPlaced = false,
  }) {
    return CheckoutState(
      draftOrderId: draftOrderId,
      orderType: orderType ?? this.orderType,
      tableId: clearTable ? null : (tableId ?? this.tableId),
      submitting: submitting ?? this.submitting,
      issues: issues ?? this.issues,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      placedOrderId: clearPlaced ? null : (placedOrderId ?? this.placedOrderId),
    );
  }
}

final checkoutControllerProvider = NotifierProvider<CheckoutController, CheckoutState>(CheckoutController.new);

class CheckoutController extends Notifier<CheckoutState> {
  @override
  CheckoutState build() => CheckoutState(draftOrderId: ref.read(uuidProvider).v4());

  void setOrderType(OrderType type) {
    state = state.copyWith(
      orderType: type,
      clearTable: type == OrderType.takeaway,
      issues: const [],
      clearError: true,
    );
  }

  void setTable(String? tableId) {
    state = tableId == null
        ? state.copyWith(clearTable: true, issues: const [], clearError: true)
        : state.copyWith(tableId: tableId, issues: const [], clearError: true);
  }

  void clearMessages() => state = state.copyWith(issues: const [], clearError: true);

  void acknowledgePlaced() => state = state.copyWith(clearPlaced: true);

  /// Saves the cart as a local order (and its outbox operation) atomically.
  /// Returns the stored order, or null when validation or storage failed (the
  /// reason is in [CheckoutState.issues] / [CheckoutState.errorMessage]).
  Future<PlacedOrder?> submit() async {
    if (state.submitting) return null;
    state = state.copyWith(submitting: true, issues: const [], clearError: true, clearPlaced: true);

    try {
      final deviceId = ref.read(currentDeviceIdProvider);
      final cashier = await ref.read(cashierRepositoryProvider).getCurrent();
      if (deviceId == null) {
        state = state.copyWith(submitting: false, errorMessage: 'Perangkat belum terdaftar.');
        return null;
      }
      if (cashier == null) {
        state = state.copyWith(submitting: false, errorMessage: 'Pilih kasir terlebih dahulu.');
        return null;
      }

      final placed = await ref.read(orderRepositoryProvider).placeOrder(
            orderId: state.draftOrderId,
            deviceId: deviceId,
            employeeId: cashier.employeeId,
            cart: ref.read(cartControllerProvider),
            orderType: state.orderType,
            tableId: state.tableId,
          );

      ref.read(cartControllerProvider.notifier).clear();
      state = CheckoutState(
        draftOrderId: ref.read(uuidProvider).v4(),
        placedOrderId: placed.order.id,
      );
      return placed;
    } on OrderValidationException catch (error) {
      state = state.copyWith(submitting: false, issues: error.issues);
      return null;
    } on AppException catch (error) {
      state = state.copyWith(submitting: false, errorMessage: error.message);
      return null;
    } catch (_) {
      // Storage failure: nothing was committed (single transaction). The same
      // draft id is kept, so pressing the button again cannot create a
      // second order if the first attempt did get stored.
      state = state.copyWith(
        submitting: false,
        errorMessage: 'Order belum tersimpan. Coba lagi; data keranjang tidak hilang.',
      );
      return null;
    }
  }
}
