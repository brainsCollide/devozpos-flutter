# DevOz POS Flutter — Architecture (Phase 1)

Phase 1 delivers the foundation of the native Android cashier app: project
setup, theme, navigation, API client, authentication, device registration,
the SQLite database and the offline sync engine that the cashier features
(Phase 2–3) will build on.

The backend contract is documented in [`API_INTEGRATION.md`](API_INTEGRATION.md).
No endpoint, payload or sync protocol was invented: everything was derived
from `devoz-pos-web` (`app/api/v1/**`, `lib/sync/**`, `lib/totals.ts`, tests).

## Layers

```
lib/
  app/          composition root: providers, router, DevozPosApp widget
  core/         framework-agnostic building blocks
    api/        Dio client + typed models (auth, outlets, devices, sync)
    auth/       token payload parsing, auth repository, PIN verifier
    config/     constants + server origin validation
    database/   Drift database, tables, repositories (catalog, outbox, cashier, summary, sync history)
    errors/     AppException hierarchy + mapping from API/Dio errors
    network/    connectivity_plus wrapper exposing a status stream
    storage/    FlutterSecureStorage session store
    sync/       sync engine, gateway, canonical JSON, outbox state, backoff, controller
    utils/      injectable clock + UUID generator (deterministic in tests)
  features/     feature-based UI + application layer
    authentication/   controller + login & cashier PIN screens
    device/           owner-token device setup screen
    dashboard/        cashier dashboard (shift hero, tiles, device, sync cards)
    sync_monitoring/  outbox queue, counters, run history, retry
    shell/            responsive shell (sidebar / bottom nav), splash
  shared/       theme tokens, reusable widgets, formatting utilities
```

Dependency rule: `features → core`, `shared → (theme/utilities only)`. Core
never imports a feature except `app/providers.dart` wiring.

## State management

Riverpod 3 (`NotifierProvider` / `AsyncNotifierProvider`, no code generation).
The composition root is `lib/app/providers.dart` + `lib/app/data_providers.dart`:

- `appDatabaseProvider`, `clockProvider`, `uuidGeneratorProvider`,
  `sessionStoreProvider`, `networkMonitorProvider`, `syncGatewayProvider`,
  `devozApiProvider`, `pinVerifierProvider` — all overridable in tests.
- `authControllerProvider` — restores the persisted session on start
  (`SessionStore` → `AuthState`: `AuthSignedOut`, `AuthOwnerSignedIn`,
  `AuthDeviceBound`); owns sign-in, device registration, sign-out, expiry.
- `syncControllerProvider` — triggers sync on app start, device bind and when
  connectivity returns; schedules retries from the outbox.
- Data streams: `outboxCountsProvider`, `outboxOperationsProvider`,
  `latestSyncRunProvider`, `syncRunsProvider`, `localSummaryProvider`,
  `activeCashierProvider`, `catalogSummaryProvider`.

## Navigation

`go_router` with an auth-aware redirect driven by `authControllerProvider`:

| State | Route |
| --- | --- |
| signed out / expired | `/login` |
| owner signed in (needs device registration) | `/setup-device` |
| device bound | shell: `/` (dashboard) and `/sync`, stacked `/cashier` |

The shell is a `StatefulShellRoute.indexedStack`: a 252px sidebar on wide
layouts and a compact header + `NavigationBar` below the 880px breakpoint.
Pending operations are badged on the Sinkron destination.

## Authentication & secrets

- **Owner login** posts to `POST auth/login` (credentials never persisted).
  The owner token lives in memory only; it is used to list outlets and call
  `POST devices`, then discarded. Only the device token is persisted.
- **Device token** is stored in `flutter_secure_storage` (Android Keystore)
  with the session metadata. On start the token payload
  (`base64url(payload).sig`) is parsed for expiry/claims; a token expiring
  within 30 days is flagged on the dashboard, an expired token forces
  `/login`. `401` responses mark the session expired.
- **Employee PIN** is verified locally against the scrypt `pin_hash` pulled
  from the server (`pointycastle` scrypt, N=16384, r=8, p=1). Every active
  employee (`owner`, `kasir`, `pelayan`) can sign in; `core/auth/employee_role.dart`
  maps the three backend roles to their labels and capabilities (`pelayan` can
  create orders and add items; payments, shifts, and cash movements remain
  `kasir`/`owner` only; voids, refunds, and discounts need an `owner`). The PIN
  is never stored and never sent; the selected employee id + timestamp are kept
  in the local DB and cleared on sign-out/expiry.

## Local database (SQLite via Drift)

`lib/core/database/tables.dart`, `schemaVersion = 1`. Migrations: bump
`schemaVersion` and add an `onUpgrade` step.

| Group | Tables |
| --- | --- |
| Sync | `OutboxRows` (operation queue), `SyncRunRows` (persistent run history), `KvRows` (catalog version, open shift, etc.) |
| Catalog cache | `CachedOutlets`, `CachedCategories`, `CachedProducts`, `CachedTables`, `CachedEmployees`, `CachedModifierGroups`, `CachedModifiers`, `CachedProductGroups`, `CachedIngredients`, `CachedRecipes`, `CachedModifierRecipes`, `CachedSubscriptions` |

Repositories: `CatalogRepository` (transactional snapshot replace, version
hash), `OutboxRepository` (enqueue with operation UUID, claim/complete/fail,
`nextRetryAt`), `SyncHistoryRepository`, `CashierRepository`,
`LocalSummaryRepository`.

## Offline sync engine

`SyncEngine.synchronize(session, trigger, pullCatalog)`:

1. **Push** unsynced outbox operations in batches of ≤ 100 (backend limit)
   with the device token. Operations are sent in creation order with their
   client UUID; the server treats them idempotently, so retries are safe.
2. Map each push result: `applied` / `duplicate` → `synced`;
   `rejected` → `failed` (permanent business error, not auto-retried);
   review-type results → `requires_review`. Only the server acknowledgement
   moves an operation out of the unsynced states.
3. **Pull** `GET sync/pull` and replace the cached catalog transactionally
   (products, variants/modifiers, tables, employees, subscription) and store
   a SHA-256 `catalog_version` + timestamp.
4. Every run is recorded in `SyncRunRows` (trigger, outcome, counts, message).

Retry policy: `BackoffPolicy` (base 5s, ×2 per attempt, cap 10 min) for
operations that carry `next_attempt_at`, and a controller-level 15s → 10 min
backoff when a catalog pull fails while the device reports online. Network
errors keep operations `pending`; validation errors become `failed` /
`requires_review` and are only retried through the explicit **Coba lagi**
action in the sync monitor.

If the server reports the device token as invalid, the engine returns a
session-invalid outcome and the controller expires the session (back to
`/login`). Pending operations stay in SQLite.

## Network status

`NetworkMonitor` wraps `connectivity_plus`. The UI distinguishes online /
offline honestly: while offline the dashboard shows cached local data with a
"Mode offline" notice, disables manual sync, and never fabricates server
statistics. `SyncController` listens to the status stream and syncs as soon as
connectivity returns.

## UI system

- Light theme, DevOz blue primary, white/neutral surfaces, Plus Jakarta Sans
  for headings and Inter for body text (bundled in `assets/fonts`).
- Shared widgets: `SectionCard`, `StatusPill`, `InlineNotice`, `EmptyState`,
  `FieldLabel`, `AppButton`, `DevozMark`.
- All copy is Indonesian (`Locale('id')` with `GlobalMaterialLocalizations`).
- Large touch targets, responsive from 412px phones to 1280px tablets.

## Testing

- `test/core/` — unit tests: API client, token payload, auth repository,
  PIN verifier (against Node-generated scrypt vectors), token payload parsing,
  outbox repository, catalog repository, cashier/summary repositories, sync
  engine (push mapping, pull, idempotent retry, conflicts), sync controller
  (backoff, connectivity, expiry), database basics.
- `test/widget/` — widget tests for login, device setup, dashboard (tablet
  and phone, online/offline, subscription states), cashier PIN, sync monitor
  and one end-to-end phone flow (login → setup → shell → cashier PIN → sign out).
- Fakes live in `test/support/`; the database is an in-memory SQLite opened
  through the real Drift schema.
- `tool/screenshots/capture_screenshots.dart` re-renders the PNGs in
  `docs/screenshots/` with real fonts (`flutter test tool/screenshots/capture_screenshots.dart`).

## Planned phases (not in this PR)

- Phase 2 — catalog browsing (categories, search, variants, modifiers), cart,
  order persistence (`order.create`, `order.add_items`, notes, tables).
- Phase 3 — shifts (`shift.open/close`, cash in/out), payments
  (`payment.add` cash/QRIS/transfer), receipt data and printing.
- Phase 4 — deeper conflict handling and monitoring polish.
- Phase 5 — integration tests on device/emulator, Android build pipeline.
