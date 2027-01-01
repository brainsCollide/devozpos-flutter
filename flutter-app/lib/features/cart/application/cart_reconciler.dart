import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';

class CartReconcileResult {
  const CartReconcileResult({required this.cart, required this.messages});

  final Cart cart;

  /// Human-readable (Indonesian) list of what changed; empty when nothing did.
  final List<String> messages;

  bool get changed => messages.isNotEmpty;
}

/// Brings a cart back in line with the **current cached catalog** after a
/// catalog pull changed prices, deactivated products or modified modifier
/// groups while the cart was open.
///
/// Lines whose product or selection is no longer valid are removed (and
/// reported); lines that are still valid are rebuilt with the current name and
/// prices. Quantity and note are preserved.
class CartReconciler {
  const CartReconciler(this._catalog);

  final CatalogRepository _catalog;

  Future<CartReconcileResult> reconcile(Cart cart) async {
    final messages = <String>[];
    var next = Cart.empty;

    for (final line in cart.lines) {
      final config = await _catalog.loadProductConfiguration(line.productId);
      if (config == null) {
        messages.add('${line.name} dihapus: produk tidak ada lagi di katalog.');
        continue;
      }
      final blocked = config.unavailableReason;
      if (blocked != null) {
        messages.add('${line.name} dihapus: $blocked');
        continue;
      }

      final CartLine rebuilt;
      try {
        rebuilt = config.buildLine(
          selectedModifierIds: line.modifiers.map((modifier) => modifier.modifierId),
          qty: line.qty,
          note: line.note,
        );
      } on ValidationException {
        messages.add('${line.name} dihapus: pilihan modifier tidak lagi valid.');
        continue;
      }

      if (rebuilt.unitPrice != line.unitPrice) {
        messages.add('Harga ${rebuilt.name} diperbarui menjadi sesuai katalog terbaru.');
      } else if (rebuilt.name != line.name) {
        messages.add('Nama ${line.name} diperbarui menjadi ${rebuilt.name}.');
      }
      next = next.add(rebuilt);
    }

    return CartReconcileResult(cart: next, messages: messages);
  }
}
