# Phase 2 — Catalog & Orders

Functional scope: read the real catalog from the local cache, build a cart,
and create orders that are stored locally and queued for sync. **No payments,
no shifts, no sync-engine changes, no backend changes.** No schema change:
Drift schema stays at v1 (`orders`, `order_items`, `cached_*` already existed),
so there is nothing to regenerate with `build_runner` and no migration.

## What was added

| Area | Where |
| --- | --- |
| Catalog reads (categories, products, search, config, tables, outlet) | `CatalogRepository` (additions), `features/catalog/` |
| Modifier rules, selection validation, product search | `features/catalog/domain/` (pure Dart) |
| Cart + totals engine | `features/cart/domain/` (pure Dart) |
| Cart/checkout state, catalog-drift reconciler | `features/cart/application/` |
| Order creation + reads, outbox enqueue | `core/database/order_repository.dart`, `features/orders/domain/` |
| Screens: Menu, product sheet, Cart, Orders, Order detail | `features/*/presentation/` |
| Navigation: tabs *Menu* and *Pesanan*, routes `/menu`, `/cart`, `/orders`, `/orders/:id` | `app/router.dart`, `features/shell/` |

## Backend endpoints consumed

Only what Phase 1 already used; Phase 2 adds **no new endpoint**:

- `GET sync/pull` (existing) → filled into `cached_*` tables by
  `CatalogRepository.replaceCatalog`; every Phase 2 screen reads that cache.
- `POST sync/push` (existing) → receives the `order.create` operations that
  Phase 2 writes into the outbox. Server acceptance of these operations has
  **not** been validated against a running backend (see Validation).

## Product variants vs. add-ons

The backend has **one** concept: a modifier group linked to a product with
`min_select` / `max_select`. There is no variant entity (no variant SKU, price
list or stock). The app does not invent one. It only derives a *display hint*:

- `min_select >= 1` → "Wajib" group (typically size/temperature); the item cannot be added until the rule is met.
- `min_select == 0` → "Opsional" group (typically add-ons).

Both are sent as `items[].modifiers[]`, priced as `base + Σ modifier prices`.
If the business later needs true variants (own SKU/stock/price), that is a
backend feature (B-12), not something to fake in the client.

## Cart rules

- A cart line is identified by **product + set of modifier ids + note**
  (`CartLine.key`). Same key → quantity grows; anything else → separate line.
  Modifier order and note whitespace do not matter.
- Quantity 1…999 (app-side guard; the backend documents "positive integer").
  Note ≤ 200 characters (app-side guard; backend documents no limit).
- The cart is **in memory** (a draft). It is lost if the app process is killed.
  Orders are the durable records.
- Totals use the backend formula (`lib/totals.ts`) in pure integer arithmetic
  with JavaScript `Math.round` (half-up) semantics; a randomized test compares
  20,000 cases against a floating-point reference.

## Order creation (`OrderRepository.placeOrder`)

One SQLite transaction writes: the `orders` row, all `order_items` rows
(name, base price, unit price, qty, note, modifier snapshot), the per-device
receipt counter, and the `order.create` outbox operation. If any step throws,
**everything** rolls back (tested with an outbox that fails after the order and
items were inserted).

Validation inside that transaction, against the same cached data:

- employee exists, is active and has a role allowed to create orders
  (Owner, Kasir, Pelayan — same mapping as PR #2, reused, not redefined);
- outlet settings are cached (needed for the service/tax/rounding snapshot);
- `takeaway` must not have a table; a `dine_in` table (optional) must exist,
  be active and belong to the outlet;
- every line: product exists and is active, every modifier exists/active and
  belongs to a linked active group, `min_select … max_select` holds per group,
  prices still equal the cached catalog.

The UI enforces the same rules, but the repository does not trust the UI.

### Catalog changed while the cart was open

If a pull changed a price or deactivated something, `placeOrder` refuses with
the affected lines, and the Cart screen offers **Perbarui keranjang**
(`CartReconciler`): valid lines are re-priced, invalid ones are removed, and the
cashier is told what changed. The server would accept a stale *base* price
(flagged `harga_beda`); the app is deliberately stricter so the cashier never
charges a price that the device itself knows is outdated.

### Duplicate prevention and retry safety

- The order id is the **idempotency key**: the checkout draft generates one
  UUID, and every retry of the same draft reuses it. `placeOrder` with an
  existing id returns the stored order (`duplicate: true`) and enqueues nothing.
- Two simultaneous calls are serialized by the transaction (tested).
- The UI also ignores a second tap while saving.
- The outbox payload is written once and never rebuilt (the server hashes the
  payload per op id). Catalog changes after saving do not alter it (tested).
- If saving fails for an unexpected reason, the same draft id is kept, so
  retrying can never create two orders.

### Local order status and sync status

`orders.status` starts as `open` (the server's initial status). Sync state is
**not** a column: it is read from the order's `order.create` outbox operation
(`pending → syncing → synced`, or `failed` / `requires_review`), so the two can
never disagree. The Orders list and detail screens update live.

## Receipt numbers — what is and is not guaranteed

Contract: `receiptNo` must be unique per outlet, otherwise the server answers
`400 data bentrok…` (a permanent failure, so the operation becomes
`requires_review`). The contract gives a device no way to reserve numbers
offline.

Format used: `<first 8 hex chars of device UUID>-<6-digit device counter>`,
e.g. `3F9A12C4-000017`.

| Scenario | Guarantee |
| --- | --- |
| Same device | **Guaranteed unique.** The counter is incremented in the same transaction as the order; if the counter row is lost, it resumes after the highest number already used (tested). |
| Restart / offline / crash | Counter and orders are in the same SQLite file, so they survive together. |
| Two devices, same outlet | **Not guaranteed, only very unlikely to collide**: requires identical 32-bit prefixes of two random UUID v4 device ids (≈ 1 in 4.3 billion per pair). |
| App data wiped, device re-registered | New device id → new prefix. |
| App data wiped but the *same* device id is reused | Counter restarts at 1 → possible repeat. Not reachable today (device token lives in secure storage and a wipe drops it), but note it. |

Because the cross-device case cannot be made airtight under the current
contract, this is documented as **B-11** in `API_INTEGRATION.md`. Safe fixes,
in order of preference (all need owner approval as backend work):

1. Server assigns the customer-facing receipt number when it applies
   `order.create` (device sends only its own local reference).
2. Make the uniqueness scope `(outlet_id, device_id, receipt_no)` or accept
   device-prefixed numbers as already unique.
3. Device registration returns a short unique `receipt_prefix` per device.

## Fix log

**Order stayed "Menunggu sinkron" although "Sinkronkan sekarang" reported success.**
Reproduced with the real `SyncEngine`. After a failed *automatic* attempt (for
example the connectivity trigger fires before the network is really usable),
the order's operation is rescheduled with a backoff delay (5 s, 10 s, … up to
10 min). The manual button ran a pass that skipped every operation still inside
that window and reported `success, 0 sent`; the order therefore stayed pending,
and the order screen hid the stored failure reason for pending orders.

Fix (small, no sync-engine rewrite):

- `OutboxRepository.releaseBackoff` + `SyncEngine.manualTrigger`: pressing
  "sync now" clears the retry delay of pending operations of this device, so it
  really sends. `attempts` is untouched (the max-attempts cap still applies)
  and automatic triggers still honour the backoff.
- The order detail screen now shows the last failure reason for pending orders
  and has a **Coba kirim sekarang** button.
- Regression tests: `test/core/order_sync_flow_test.dart` (real engine, real
  database, scripted transport).

## Limitations (deliberate, documented)

- **B-11** Receipt numbers: see above.
- **B-12** No variant entity, no per-product availability beyond `active`, no
  product description/stock flag. "Availability" in the UI = product active and
  its modifier rules satisfiable. Images load from `image_url` when online and
  fall back to a placeholder offline (no image cache dependency was added).
- **B-13** Undocumented semantics, handled conservatively: a group with
  `max_select = 0` accepts nothing; a required group with fewer active options
  than `min_select` makes the product not orderable; *inactive* groups/modifiers
  are ignored (not offered, not counted). If the server still enforces inactive
  groups, such an order would be rejected at sync — verify against `lib/sync.ts`.
- **B-14** Modifier price drift: the server rejects an `order.create` whose
  modifier `price` differs from its master (`harga modifier … tidak sesuai
  master`). That failure is permanent and the payload cannot be edited, so the
  operation would sit in `requires_review`. It can only happen if the owner
  changes a modifier price between this device's last pull and the sync of an
  offline order. Suggested backend change: treat it like base-price drift
  (accept, use master price, add a `review_flags` entry).
- Discounts (need owner approval), adding items to an existing order, voiding
  items and payments are **not** in Phase 2.
- No quick-add from the product grid: every product opens its detail sheet.
- Cart is not persisted across process death.
- Server acceptance of queued orders is **not validated** here.

## Validation

### Run in the authoring sandbox (no Flutter SDK available)

The sandbox has no Flutter and cannot reach the Flutter SDK or pub.dev, so
`flutter analyze`, `flutter test` and `flutter build apk --debug` were **not**
run. What was done instead, with the Dart 3.14.5 SDK plus Drift 2.36, sqlite3
3.9.5 (patched to the system SQLite 3.45 library) and Riverpod 3.5 sources
from GitHub, and a minimal stand-in for `package:flutter_test`:

| Suite | Tests | Result |
| --- | --- | --- |
| `test/features/cart/cart_test.dart` | 16 | pass |
| `test/features/cart/order_totals_test.dart` | 7 | pass |
| `test/features/cart/cart_reconciler_test.dart` | 4 | pass |
| `test/features/cart/checkout_controller_test.dart` | 10 | pass |
| `test/features/catalog/modifier_config_test.dart` | 21 | pass |
| `test/features/orders/receipt_and_payload_test.dart` | 8 | pass |
| `test/core/product_dto_test.dart` | 8 | pass |
| `test/core/catalog_queries_test.dart` | 16 | pass |
| `test/core/order_repository_test.dart` | 30 | pass |
| `test/core/order_sync_flow_test.dart` (real `SyncEngine`) | 7 | pass |
| Phase 1 suites that need no Flutter: `app_database` 2, `backoff` 5, `employee_role` 5 | 12 | pass |

Also type-checked with the Dart compiler front end: all domain, repository,
controller and provider files. **Not compiled, not executed anywhere:** the
screens (`*_screen.dart`, `product_sheet.dart`, `order_pills.dart`), the router
and shell edits. They follow the existing widget APIs by reading, but a
compile error there is possible until you run the commands below.

### Must be run in your Flutter environment

```bash
cd flutter-app
flutter pub get
flutter analyze
flutter test                 # runs all Phase 1 + Phase 2 suites with the real flutter_test
flutter build apk --debug
```

Then a manual pass on a device/emulator (recommended before merging):

1. Sign in, register device, press **Sinkronkan** once online.
2. Menu tab: categories, search, open a product with a required group — the
   add button stays disabled until the rule is met; `max_select` blocks extras.
3. Turn on airplane mode; Menu still loads; add items; Cart → **Simpan order**.
4. Orders tab: the order shows **Menunggu sinkron**; kill and reopen the app —
   it is still there.
5. Go online, press **Sinkronkan sekarang**: the badge should move to
   **Tersinkron**. If the server rejects the order, the badge turns red and the
   detail screen shows the server message (this is the one end-to-end check
   nothing in this repository can prove yet).
