import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/core/database/order_repository.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/utils/uuid_generator.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';

import 'fixtures.dart';

/// Controllable clock (kept local so Phase 2 domain tests do not need the
/// network/storage fakes that `fakes.dart` pulls in).
class MutableClock {
  MutableClock(this.current);

  DateTime current;

  DateTime call() => current;

  void advance(Duration duration) => current = current.add(duration);
}

/// Deterministic UUID-shaped ids: `00000000-0000-4000-8000-000000000001`, …
class SequentialUuids implements UuidGenerator {
  SequentialUuids([this._n = 0]);

  int _n;

  @override
  String v4() => '00000000-0000-4000-8000-${(++_n).toString().padLeft(12, '0')}';
}

class Phase2Env {
  Phase2Env._(this.db, this.clock, this.uuids, this.catalog, this.outbox, this.orders);

  final AppDatabase db;
  final MutableClock clock;
  final SequentialUuids uuids;
  final CatalogRepository catalog;
  final OutboxRepository outbox;
  final OrderRepository orders;

  static Phase2Env create({AppDatabase? database, int uuidStart = 0, OutboxRepository Function(AppDatabase, SequentialUuids, MutableClock)? outboxFactory}) {
    final db = database ?? openMemoryDatabase();
    final clock = MutableClock(fixedNow);
    final uuids = SequentialUuids(uuidStart);
    final catalog = CatalogRepository(db, clock: clock.call);
    final outbox = outboxFactory?.call(db, uuids, clock) ?? OutboxRepository(db, uuids: uuids, clock: clock.call);
    final orders = OrderRepository(db, catalog: catalog, outbox: outbox, uuids: uuids, clock: clock.call);
    return Phase2Env._(db, clock, uuids, catalog, outbox, orders);
  }

  Future<void> seed({Map<String, dynamic> Function(Map<String, dynamic> json)? mutate}) async {
    final json = sampleCatalogJson();
    await catalog.replaceCatalog(CatalogSnapshot.fromJson(mutate == null ? json : mutate(json)));
  }

  Future<void> close() => db.close();

  /// Coffee with the required "Large" option (+ optional extra shot) and tea.
  Future<Cart> sampleCart({int coffeeQty = 2, bool withShot = true, String? note = 'less sugar', bool withTea = true}) async {
    final coffee = (await catalog.loadProductConfiguration(coffeeProductId))!;
    var cart = Cart.empty.add(
      coffee.buildLine(
        selectedModifierIds: ['mod-large', if (withShot) 'mod-shot'],
        qty: coffeeQty,
        note: note,
      ),
    );
    if (withTea) {
      final tea = (await catalog.loadProductConfiguration(teaProductId))!;
      cart = cart.add(tea.buildLine(selectedModifierIds: const [], qty: 1));
    }
    return cart;
  }
}
