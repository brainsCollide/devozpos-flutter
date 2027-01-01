# DevOz POS — API Integration Contract

This document is the result of auditing the existing DevOz POS backend
(`brainsCollide/devoz-pos-web`, branch `main`). It is the contract the Flutter
cashier app is allowed to depend on. Nothing in this document is invented:
every endpoint, field, limit and error below was read from:

- `app/api/v1/[...path]/route.ts` → `lib/api.ts` (router and owner endpoints)
- `lib/sync.ts` (device sync engine: `sync/pull`, `sync/push` and every op type)
- `lib/auth.ts`, `lib/idempotency.ts`, `lib/totals.ts`, `lib/subscription.ts`
- `db/schema.sql` (columns, constraints)
- `test/sync.test.ts`, `test/payment-shift-validation.test.ts` (payload examples)
- `README.md` (documented business rules)

Sections marked **Backend dependency** list behaviour the app needs but the
current API does not provide. The app never calls endpoints that do not exist.

---

## 1. Transport, base URL and conventions

| Item | Value |
| --- | --- |
| Base URL | `<web-origin>/api/v1/` (for example `https://pos.example.id/api/v1/`) |
| Content type | `application/json` for every request and response |
| Auth header | `Authorization: Bearer <token>` |
| Error body | `{ "error": "<human readable message>" }` with a matching HTTP status |
| Amounts | Integer Rupiah (`int`), never decimals or floats |
| Quantities | Positive integers |
| Timestamps | ISO-8601 UTC strings in request payloads (`at`); responses from Postgres are ISO strings |
| IDs | UUID v4 strings generated on the device for every operation entity |

HTTP status codes returned by the API:

| Status | Meaning |
| --- | --- |
| 200 / 201 | Success (the API always answers 200 with a JSON body) |
| 400 | Validation error, malformed JSON, or a database constraint (`data bentrok…`, `data tidak valid atau bentrok`) |
| 401 | Missing/expired token, deactivated device (`perangkat dinonaktifkan`), or invalidated owner session (`sesi berakhir, silakan login lagi`) |
| 402 | Subscription fully expired — `POST sync/push` is rejected as a whole |
| 403 | Token role is not allowed for this endpoint (`tidak diizinkan untuk perangkat`, `laporan hanya untuk owner`, …) |
| 404 | Resource not found (`tidak ditemukan`) |
| 405 | Method not allowed for the path |
| 409 | Business conflict (shift already open, order already paid, op id payload conflict, …) |
| 429 | Rate limit (`terlalu banyak percobaan, coba lagi 15 menit lagi`) |
| 500 | Unexpected server error (`kesalahan server`) |

There is **no CORS concern** for the native app. Requests are plain HTTPS.

---

## 2. Token format

Tokens are compact HMAC tokens, not JWTs: `base64url(payload).base64url(HMAC-SHA256(payload, AUTH_SECRET))`.

Decoded payload fields (`lib/auth.ts`):

```json
{
  "t": "<tenant uuid>",
  "role": "owner" | "device",
  "u": "<owner user uuid>",        // owner tokens only
  "v": 1,                            // owner token_version, owner tokens only
  "o": "<outlet uuid>",             // device tokens only
  "d": "<device uuid>",             // device tokens only
  "exp": 1893456000000              // epoch milliseconds
}
```

| Token | Lifetime | Minted by |
| --- | --- | --- |
| Owner token | 7 days | `POST auth/login` (or `auth/register`, `auth/change-password`) |
| Device token | 365 days | `POST devices` — returned **once** in the response |

Rules for the app:

- The payload is read **only** for display (device id, outlet id) and to check
  `exp` locally. It is never trusted for authorization decisions; the server
  re-verifies the signature on every request.
- A token whose `exp` is in the past, whose `role` is not `device`, or that has
  no `o` / `d`, is treated as an expired session.
- Owner tokens are used only transiently during device provisioning and are
  never persisted to disk.
- Every `401` from a device-authenticated call means the device session is no
  longer valid (expired, secret rotated, or device deactivated) and the app must
  re-authenticate. Pending local operations are **never** deleted because of it.

---

## 3. Authentication endpoints

### `POST auth/login`

- Auth: none.
- Request: `{ "email": string, "password": string }` (email is trimmed, lower-cased, max 200 chars).
- Response: `{ "token": "<owner token>" }`.
- Errors: `401 email atau password salah`; `429 terlalu banyak percobaan, coba lagi 15 menit lagi`
  (5 attempts per email per 15 minutes — a successful login clears the counter).
- Note: there is **no cashier (employee) login endpoint**. Only the business
  owner has credentials. Cashiers are employees with a PIN verified offline
  against `pin_hash` delivered by `sync/pull` (see §5).
- Offline: not available.

### `POST auth/register`

- Auth: none. Creates a tenant + owner. Request `{ email, password (min 8), business }`.
- Not used by the cashier app (owner onboarding happens on the web dashboard).

### `POST auth/logout-all`, `POST auth/change-password`

- Auth: owner. Not used by the cashier app.

---

## 4. Device provisioning endpoints (owner token required)

### `GET outlets`

- Auth: owner.
- Response: array of
  `{ tenant_id, id, name, service_bp, tax_bp, tax_inclusive, round_to, receipt_footer }`.
- `service_bp` / `tax_bp` are basis points ×100 (`1000` = 10 %); `round_to` is the
  rounding unit in Rupiah.
- Used by the app's "Register device" step so the owner can pick the outlet the
  cashier device belongs to.

### `POST devices`

- Auth: owner.
- Request: `{ "outlet_id": uuid, "name": string }`.
- Response: `{ "id": "<device uuid>", "token": "<device token>" }`.
- The token is returned **once**; `GET devices` only returns `{ id, name, outlet_id, active }`.
- This is the only way to obtain a device token. See §9 for the pairing-code
  backend dependency.

### `GET devices`, `DELETE devices/:id`

- Auth: owner. `DELETE` deactivates the device (`{ ok: true }`); a deactivated
  device receives `401 perangkat dinonaktifkan` on every call.

---

## 5. Device sync endpoints (device token required)

These are the **only** endpoints a device token may call. Any other path with a
device token returns `403 tidak diizinkan untuk perangkat`.

### `GET sync/pull`

Auth: device. No parameters. Returns a full catalog snapshot for the device's
tenant/outlet:

```json
{
  "outlet": { "id", "tenant_id", "name", "service_bp", "tax_bp", "tax_inclusive", "round_to", "receipt_footer" },
  "categories": [{ "tenant_id", "id", "name", "active" }],
  "products": [{ "tenant_id", "id", "category_id", "name", "sku", "price", "image_url", "active" }],
  "tables": [{ "tenant_id", "id", "outlet_id", "area", "name", "active" }],
  "employees": [{ "id", "name", "role", "active", "pin_hash" }],
  "modifierGroups": [{ "tenant_id", "id", "name", "min_select", "max_select", "active" }],
  "modifiers": [{ "tenant_id", "id", "group_id", "name", "price", "active" }],
  "productGroups": [{ "product_id", "group_id" }],
  "ingredients": [{ "id", "name", "unit", "min_qty", "active", "stock" }],
  "recipes": [{ "product_id", "ingredient_id", "qty" }],
  "modifierRecipes": [{ "modifier_id", "ingredient_id", "qty" }],
  "subscription": { "plan", "until", "grace_until", "grace_days", "state", "days_left" }
}
```

Notes:

- Soft-deleted rows are included with `active: false`; the app must not show
  inactive products/categories/modifiers as orderable.
- `employees` is tenant-wide (no outlet scoping) and contains inactive rows
  too; the app stores them all and lists every active role (`owner`, `kasir`,
  `pelayan`) for device sign-in. Role capabilities follow the table below:
  `pelayan` may create orders and add items, while payments, shifts, cash
  movements, and owner approvals stay restricted.
- `employees[].role` is `owner | kasir | pelayan`. `pin_hash` is the owner's
  scrypt hash `"<salt hex>:<derived key hex>"` (`scrypt(pin, saltString, 32)`
  with Node defaults N=16384, r=8, p=1) and exists **only** so a device can
  verify a cashier PIN offline. It is never displayed.
- `subscription.state` is `active | grace | expired`. During `expired`,
  `sync/push` answers `402`; offline transactions stay on the device. The app
  must warn the cashier on `grace` and block sync on `expired`.
- There is **no catalog version** in the payload. The app computes its own
  content hash over the catalog sections and stores it as `catalog_version`.
- Offline: not available. Catalog stays cached locally.

### `POST sync/push`

Auth: device. Request:

```json
{ "ops": [{ "id": "<uuid>", "type": "<op type>", "data": { } }] }
```

- `ops` must be an array of **1–100** operations, sent in the order they
  happened. A non-array or > 100 returns `400 ops maksimal 100`.
- If the tenant subscription is `expired`, the whole request returns
  `402 masa langganan sudah berakhir…` and nothing is applied.

Response:

```json
{
  "results": [
    { "id": "<op uuid>", "ok": true, "status": "applied" },
    { "id": "<op uuid>", "ok": true, "status": "duplicate" },
    { "id": "<op uuid>", "ok": false, "error": "nominal melebihi sisa tagihan", "retry": false },
    { "id": "<op uuid>", "ok": false, "error": "kesalahan server", "retry": true }
  ]
}
```

Semantics (from `push()` in `lib/sync.ts`):

- Every op is applied in its **own database transaction**; results are in request order.
- `applied`: the op executed.
- `duplicate`: this `id` was already recorded before — either the earlier attempt
  succeeded or its client never saw the response. Nothing is applied twice.
  A device may therefore re-send any unacknowledged op safely.
- `ok: false, retry: false`: permanent failure (validation, business rule,
  `4xx`, or a database constraint). The transaction was rolled back and the op
  id was **not** recorded, so the same id may be re-sent after the data is
  corrected. The app must stop retrying automatically and surface the error
  (state `requires_review`).
- `ok: false, retry: true`: transient server-side failure (`kesalahan server`).
  Rolled back, id not recorded → safe to retry with backoff.
- `sync_ops` uniqueness is `(tenant_id, op_id)`. The server stores
  `payload_hash = sha256(canonicalJson({ id, type, data }))` where
  `canonicalJson` recursively sorts object keys and omits `undefined`.
  Re-sending the same `id` with a **different** payload returns
  `ok: false, retry: false, error: "konflik: op id sudah dipakai untuk payload yang berbeda"`.
  → **The app must persist the exact payload of an op when it is created and
  never edit it afterwards.**
- A payment that arrives after its order is paid/void/refunded, or after its
  shift is closed, is still stored (with `payments.review_reason`) but the op
  result is `{ ok: true, status: "applied" }` with no review flag. See
  Backend dependency B-9.

#### Operation types

All ids are UUIDs generated on the device. `employeeId` is an active employee
of the tenant. `at` is an ISO-8601 timestamp from the device clock.

Role rules enforced by the server for every transaction op:

| Op | Allowed employee role for the acting employee |
| --- | --- |
| `order.create`, `order.add_items` | any active employee (`owner`, `kasir`, `pelayan`) |
| `payment.add`, `shift.open`, `shift.close`, `cash.in`, `cash.out` | `kasir` or `owner` |
| `item.void`, `order.refund`, any `discount > 0` | requires `approvedBy` / `discountApprovedBy` = an active `owner` employee id |

##### `shift.open`

```json
{ "id": "<shift uuid>", "employeeId": "<uuid>", "openingCash": 500000, "at": "<iso>" }
```

- `openingCash`: integer `0…1_000_000_000`.
- A device may have only **one** open shift; a second `shift.open` returns
  `409 masih ada shift terbuka di perangkat ini` (also enforced by a unique index).

##### `shift.close`

```json
{ "id": "<the open shift uuid>", "employeeId": "<uuid>", "countedCash": 480000, "at": "<iso>" }
```

- `data.id` is the **shift id** to close (the op's own `id` is separate).
- Blind close: the server does not return the expected cash or the difference.
  The app computes both locally.
- `409 shift tidak ditemukan atau sudah ditutup`.

##### `cash.in` / `cash.out`

```json
{ "id": "<cash movement uuid>", "shiftId": "<uuid>", "employeeId": "<uuid>", "amount": 100000, "reason": "tambah modal", "at": "<iso>" }
```

- `amount` integer `1…1_000_000_000`; `reason` trimmed, 1–200 characters.
- Shift must belong to the device's outlet and still be open
  (`404 shift tidak ditemukan`, `409 shift sudah ditutup`).

##### `order.create`

```json
{
  "id": "<order uuid>",
  "employeeId": "<uuid>",
  "receiptNo": "K1-0001",
  "orderType": "dine_in",
  "tableId": "<optional table uuid>",
  "serviceBp": 0,
  "taxBp": 1000,
  "taxInclusive": false,
  "roundTo": 1,
  "discount": 0,
  "discountApprovedBy": "<owner employee uuid, required when discount > 0>",
  "at": "<iso>",
  "items": [
    {
      "id": "<order item uuid>",
      "productId": "<uuid>",
      "name": "Kopi Susu",
      "price": 20000,
      "qty": 2,
      "note": "",
      "modifiers": [{ "modifierId": "<uuid>", "name": "Large", "price": 5000 }]
    }
  ]
}
```

- `orderType`: `dine_in` (default when omitted) or `takeaway`. `takeaway` with a
  `tableId` is rejected. `tableId` must exist in the device's outlet (`404`).
- `serviceBp`, `taxBp`, `taxInclusive`, `roundTo` are the outlet snapshot taken
  from the pulled `outlet` at order time.
- `receiptNo` is unique per outlet (`400 data bentrok…` on duplicates).
- `discount`: integer ≥ 0; if > 0, `discountApprovedBy` must be an active owner.
- `items[].price` is the **base** product price in the item snapshot; the server
  stores `unit price = base + Σ master modifier prices`. If `price` differs from
  the current menu price the order is still accepted, totals use the device
  price, and the order gets a `review_flags` entry (`harga_beda`).
- `items[].modifiers[].modifierId` must be unique, must belong to a modifier
  group linked to the product via `product_groups`, and the number selected per
  group must satisfy `min_select…max_select`. Names and prices are taken from
  master data; if the client sends `price` it must equal the master price or the
  op fails (`harga modifier … tidak sesuai master`).
- `items[].id` becomes the order item id; it is needed later for `item.void`.
- Totals are always recalculated by the server (`lib/totals.ts`):

  ```text
  base      = max(0, subtotal − discount)
  service   = round(base × serviceBp / 10000)
  beforeTax = base + service
  tax       = taxInclusive ? round(beforeTax × taxBp / (10000 + taxBp))
                           : round(beforeTax × taxBp / 10000)
  rawTotal  = beforeTax + (taxInclusive ? 0 : tax)
  total     = round(rawTotal / roundTo) × roundTo
  ```

- Order status starts `open`; becomes `paid` when recorded payments cover the
  total, `void` when no items and no payment remain, `refunded` after a refund.

##### `order.add_items`

```json
{ "orderId": "<uuid>", "employeeId": "<uuid>", "items": [ /* same item shape as order.create */ ] }
```

- Only for an `open` order belonging to the device's outlet (`409 order sudah selesai`, `404 order tidak ditemukan`).
- Item validation and `review_flags` behave exactly like `order.create`.

##### `payment.add`

```json
{
  "id": "<payment uuid>",
  "orderId": "<uuid>",
  "employeeId": "<uuid>",
  "method": "cash",
  "amount": 46200,
  "shiftId": "<open shift uuid — required for cash>",
  "at": "<iso>"
}
```

- `method`: `cash | qris | transfer`. `amount` integer `1…1_000_000_000`.
- `cash` **requires** `shiftId`, and that shift must belong to the device
  (`403 shift bukan milik perangkat ini`) and be open.
- `qris` / `transfer` may omit `shiftId`; if provided it must be an outlet shift.
- Split payments are supported: while the order is `open`, `amount` may not
  exceed `total − paid` (`400 nominal melebihi sisa tagihan`). When payments
  reach the total the order becomes `paid`.
- If the order is already `paid`/`void`/`refunded`, or the referenced shift is
  already closed, the payment is stored with `review_reason` and **does not**
  change the order, shift cash or reports. The app must guard against this
  locally (close the bill before accepting money), but must never drop the
  operation.

##### `item.void`

```json
{ "orderId": "<uuid>", "itemId": "<item uuid>", "reason": "salah input", "approvedBy": "<owner employee uuid>", "stock": "return", "at": "<iso>" }
```

- Open order only. `reason` required. `approvedBy` must be an active owner.
- `stock: "return"` returns recipe stock (`void_return`); any other/omitted
  value returns and re-consumes it (`void_discard`, net zero, auditable).
- `409 item tidak ditemukan atau sudah batal` if the item was already voided.
- Totals and order status are recalculated; an order with no items and no
  payment becomes `void`.

##### `order.refund`

```json
{
  "id": "<refund uuid>",
  "orderId": "<uuid>",
  "employeeId": "<uuid>",
  "approvedBy": "<owner employee uuid>",
  "reason": "pelanggan batal",
  "method": "cash",
  "shiftId": "<open shift uuid — required when method is cash>",
  "stock": "return",
  "at": "<iso>"
}
```

- Only `paid` orders (`409 hanya order lunas yang bisa direfund`), once per order.
- `method` defaults to `cash`; `cash` requires an open outlet shift.
- `stock: "return"` restores recipe stock (`refund_return`); otherwise stock is
  consumed (`discard`).

---

## 6. Owner-only endpoints (reference, not used by the cashier app)

Documented for completeness; the device token gets `403`.

| Endpoint | Purpose |
| --- | --- |
| `GET/POST/PUT/DELETE categories, products, tables, ingredients, employees, modifier-groups, modifiers` | CRUD (DELETE = deactivate) |
| `GET/PUT products/:id/recipe`, `PUT modifiers/:id/recipe` | Product/modifier recipes (`{ items: [{ ingredient_id, qty }] }`) |
| `PUT products/:id/groups`, `GET products/:id/groups`, `GET product-groups` | Modifier group links (`{ group_ids: [...] }`) |
| `POST ingredients/:id/adjust` | Stock adjustment `{ qty, reason }` |
| `PUT outlets/:id` | Outlet settings (service/tax bp, tax_inclusive, round_to, receipt_footer) |
| `GET subscription` | Subscription status |
| `GET orders/recent?limit=5` | Latest paid orders (owner only) |
| `GET reviews?limit=50` | Held payments and price-flagged orders (owner only) |
| `GET reports/daily`, `reports/shifts`, `reports/adjustments` | Reports (owner only) |

---

## 7. Error handling contract for the app

| Situation | App mapping |
| --- | --- |
| No connectivity, DNS failure, timeout | `NetworkException` → op stays `pending`, retry with exponential backoff |
| `401` on any device call | Device session invalid → route to sign-in, keep outbox, stop syncing |
| `402` on `sync/push` | Subscription expired → keep ops `pending`, show banner, stop auto-retry until subscription state changes |
| `403` on device call | Programming error (owner-only path) — do not retry |
| `409` on a push op | `ok:false, retry:false` from the result itself (not an HTTP status) |
| `ok:false, retry:true` | Transient → `pending` + backoff |
| `ok:false, retry:false` | Permanent → `requires_review`, never auto-retried |
| `429` on login | Show server message; user waits |
| `5xx` | Retryable for GET; for push, only the affected ops (server returned retry flag) |

Retry policy (implemented in `core/sync/backoff.dart`):

```text
delay(attempt) = min(baseDelay × 2^(attempt − 1), maxDelay)   // default base 5 s, max 10 min
```

After `maxAttempts` (default 8) transient failures an op moves from `pending`
to `failed` and needs a manual retry from the sync monitor.

---

## 8. Offline compatibility matrix

| Capability | Offline behaviour | Uses |
| --- | --- | --- |
| Restore device session | Works from secure storage + local expiry check | device token |
| Verify cashier PIN | Works offline | `employees.pin_hash` from last pull |
| Browse catalog | Works from SQLite cache | last `sync/pull` |
| Create order / add items / void | Local write + outbox op | `order.create`, `order.add_items`, `item.void` |
| Open/close shift, cash in/out | Local write + outbox op | `shift.open`, `shift.close`, `cash.in`, `cash.out` |
| Take payment | Local write + outbox op | `payment.add` |
| Refund | Local write + outbox op | `order.refund` |
| Login / device provisioning | Requires network | owner token |
| Catalog refresh / push | Requires network | device token |

---

## 9. Backend dependencies (missing endpoints / behaviours)

These are **not** implemented in `devoz-pos-web` today. The Flutter app works
around each one without inventing endpoints; changes here would be new backend
work and require owner approval.

| ID | Dependency | Current workaround in the app |
| --- | --- | --- |
| B-1 | **Device pairing / self-registration.** No endpoint lets a device register itself (e.g. with a short pairing code). Only an owner token can `POST devices`. | Owner signs in on the device once → picks outlet → `POST devices` → device token is stored; owner token is discarded. |
| B-2 | **`GET devices/me`.** A device token cannot read its own profile (name, outlet name, active flag). | Identity comes from the token payload (`d`, `o`) + values stored at provisioning time. Outlet name comes from `sync/pull`. |
| B-3 | **Device token rotation.** Token is fixed for 365 days and shown once; no refresh endpoint. | When it expires (or the device is deactivated) the owner must sign in again and register a new device; old device rows can be deactivated in the dashboard. |
| B-4 | **Server-side shift snapshot.** `sync/pull` returns no shifts and there is no `GET shifts/current`. | Shift status is derived from the local DB (ops created on this device). After an app reinstall, an open server-side shift can only be detected from the `409` on `shift.open`. |
| B-5 | **Catalog version / delta sync.** `sync/pull` is a full snapshot without `updated_at` or version. | App hashes the catalog sections (SHA-256) to produce `catalog_version` and shows when it last changed. |
| B-6 | **Employee auth endpoint.** No PIN login API; employees cannot log in remotely. | PIN is verified locally against `pin_hash` (scrypt) from `sync/pull`; the PIN is never stored. |
| B-7 | **Order history for devices.** `GET orders/recent` is owner-only; devices cannot re-download past orders/payments/shifts. | Local SQLite is the only history on the device; a reinstall loses unsynced history of synced orders. |
| B-8 | **Receipt data endpoint.** No endpoint returns a formatted receipt. | Receipt data is built locally from the order snapshot + `outlet.receipt_footer` (Phase 3). |
| B-9 | **Push result lacks review status.** A `payment.add` stored with `review_reason` still returns `ok:true, status:"applied"`. | The app prevents conflicting payments locally; the owner sees held payments in `GET reviews` on the dashboard. Backend could add `review_reason` to the result. |
| B-10 | **Push result does not echo server totals.** `order.create`/`order.add_items` return no order total or status. | App computes totals with the same formula as `lib/totals.ts` and stores them locally. |
| B-11 | **Offline-unique receipt numbers.** `receiptNo` must be unique per outlet, but a device cannot reserve numbers offline. | `<first 8 hex of device id>-<per-device counter>`: unique per device by construction, unique across devices with very high probability but not guaranteed. Proposed: server-assigned receipt number, or per-device scope/prefix (see `docs/PHASE2_CATALOG_ORDERS.md`). |
| B-12 | **No variant entity / availability / stock flag on products.** Only modifier groups and `active`. | Variants are not modelled; "Wajib" modifier groups cover size-like choices. Availability = active + satisfiable modifier rules. |
| B-13 | **Undocumented modifier-group edge cases** (`max_select = 0`, inactive groups linked to a product, note/qty limits). | Conservative client rules documented in `docs/PHASE2_CATALOG_ORDERS.md`; verify against the backend source. |
| B-14 | **Modifier price drift fails `order.create` permanently.** Payloads cannot be edited after queuing. | Order stays `requires_review`; suggest treating it like base-price drift (`review_flags`). |

---

## 10. Verified payload examples

Taken from `test/sync.test.ts` (owner creates tenant, employee, product, device):

```json
{
  "id": "6c1c2f5e-8d0a-4b0c-9f9e-7f5b1b1e9a10",
  "type": "order.create",
  "data": {
    "id": "b8a0c7da-4b3f-4e0e-9f2d-1f0d9b0a9c11",
    "employeeId": "<kasir employee uuid>",
    "receiptNo": "K1-1",
    "serviceBp": 500,
    "taxBp": 1000,
    "taxInclusive": false,
    "roundTo": 100,
    "at": "2026-12-30T08:00:00.000Z",
    "items": [
      { "id": "<item uuid>", "productId": "<product uuid>", "name": "Kopi", "price": 20000, "qty": 2 }
    ]
  }
}
```

```json
{ "id": "<op uuid>", "type": "shift.open", "data": { "id": "<shift uuid>", "employeeId": "<uuid>", "openingCash": 0, "at": "<iso>" } }
```

```json
{ "id": "<op uuid>", "type": "payment.add", "data": { "id": "<payment uuid>", "orderId": "<order uuid>", "shiftId": "<shift uuid>", "employeeId": "<uuid>", "method": "cash", "amount": 46200, "at": "<iso>" } }
```
