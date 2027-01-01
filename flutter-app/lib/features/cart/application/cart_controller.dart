import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/features/cart/application/cart_reconciler.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';

/// The register's working cart. It lives in memory only: it is a draft, not a
/// record. Orders (the durable records) are written by `OrderRepository`.
final cartControllerProvider = NotifierProvider<CartController, Cart>(CartController.new);

class CartController extends Notifier<Cart> {
  @override
  Cart build() => Cart.empty;

  void addLine(CartLine line) => state = state.add(line);

  void remove(String key) => state = state.remove(key);

  void increment(String key) => state = state.increment(key);

  void decrement(String key) => state = state.decrement(key);

  void setNote(String key, String? note) => state = state.updateNote(key, note);

  void clear() => state = Cart.empty;

  /// Re-validates the cart against the current cached catalog; returns what
  /// changed so the screen can tell the cashier.
  Future<List<String>> refreshFromCatalog() async {
    final result = await CartReconciler(ref.read(catalogRepositoryProvider)).reconcile(state);
    state = result.cart;
    return result.messages;
  }
}
