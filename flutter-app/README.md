# DevOz POS — Flutter Cashier App

Native Android cashier application for DevOz POS, built with Flutter, Riverpod
and SQLite (Drift). It consumes the existing DevOz POS API — there is no new
backend and no invented endpoint.

This repository currently contains **Phase 1 — Foundation** (see
[Roadmap](#roadmap)): project setup, theme, navigation, API client,
authentication, device registration, SQLite database, the offline operation
queue/sync engine and the base shell (login, device setup, dashboard, cashier
PIN, sync monitor).

## Screenshots

Rendered from the real widget tree by `tool/screenshots/capture_screenshots.dart`
(fixed clock, in-memory SQLite, fake API/network gateway).

| Login (phone) | Login (tablet) |
| --- | --- |
| ![Login phone](docs/screenshots/01-login-phone.png) | ![Login tablet](docs/screenshots/02-login-tablet.png) |

| Device setup (owner) | Dashboard — online (tablet) |
| --- | --- |
| ![Device setup](docs/screenshots/03-device-setup-tablet.png) | ![Dashboard tablet](docs/screenshots/04-dashboard-tablet-online.png) |

| Dashboard — offline (phone) | Sync monitor (tablet) | Cashier PIN (phone) |
| --- | --- | --- |
| ![Dashboard phone offline](docs/screenshots/05-dashboard-phone-offline.png) | ![Sync monitor](docs/screenshots/06-sync-monitor-tablet.png) | ![Cashier PIN](docs/screenshots/07-cashier-pin-phone.png) |

## What Phase 1 includes

- **Authentication** — owner login (`POST auth/login`) to provision a device;
  device token stored in Android Keystore via `flutter_secure_storage`;
  session restore on launch; expiry handling; logout. Owner token and
  passwords are never persisted.
- **Device registration** — outlet picker (`GET outlets`) and
  `POST devices` with the owner token; the returned device token becomes the
  persistent session; outlet name comes from the catalog pull.
- **Cashier dashboard** — current shift status, active cashier, device
  identity, today's local summary, pending sync count, network status. While
  offline it shows cached data only and never fabricates server statistics.
- **Employee sign-in** — every active employee (`owner`, `kasir`, `pelayan`)
  from the cached catalog, PIN verified locally against the scrypt `pin_hash`
  (PIN never stored or sent). Role labels and capabilities mirror the backend.
- **Offline sync** — persistent outbox (operation UUIDs), idempotent push in
  batches of ≤ 100, result mapping to `pending / syncing / synced / failed /
  requires_review`, exponential backoff, manual retry for failed operations,
  transactional catalog pull with a catalog version hash, persistent sync
  history, sync on launch / device bind / connectivity return.
- **Sync monitor** — queue with filters, counters, failure messages, "Coba
  lagi", run history.

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the architecture and
[`docs/API_INTEGRATION.md`](docs/API_INTEGRATION.md) for the API contract,
offline compatibility matrix and backend dependencies.

## Tech stack

- Flutter 3.50 (stable), Dart 3.14
- Riverpod 3 (state), go_router (navigation)
- Drift + SQLite (local database, code-generated)
- Dio (HTTP), connectivity_plus (network status)
- flutter_secure_storage (device token), pointycastle (scrypt PIN check)
- Fonts: Plus Jakarta Sans + Inter (bundled, OFL)

## Getting started

```bash
cd flutter-app
flutter pub get

# Generate Drift code (already committed as lib/core/database/app_database.g.dart)
dart run build_runner build --delete-conflicting-outputs

flutter run                      # on an Android device/emulator
# optional: prefill the server field on the login screen
flutter run --dart-define=API_BASE_URL=https://pos.restoran.id
```

The login screen accepts any HTTPS server origin (plain HTTP only for
`localhost`, `127.0.0.1` and `10.0.2.2` during development).

## What Phase 2 adds

Catalog browsing (categories, search, product sheet with modifier rules), a
cart, and local order creation with an atomic outbox enqueue. Payments, shifts
and changes to the sync engine are **not** part of it. Design decisions,
receipt-number guarantees, backend limitations and the validation status are
in [`docs/PHASE2_CATALOG_ORDERS.md`](docs/PHASE2_CATALOG_ORDERS.md).

## Tests and checks

```bash
flutter analyze
flutter test

# Regenerate the screenshots in docs/screenshots/
flutter test tool/screenshots/capture_screenshots.dart
```

Phase 1 verification status (Flutter 3.50.4 in this workspace):

- `flutter analyze` — no issues.
- `flutter test` — 124 tests passing (unit + widget), covering token parsing,
  API client, auth repository, employee role mapping (owner/kasir/pelayan),
  PIN verifier (Node-generated scrypt vectors), outbox/catalog/cashier/summary
  repositories, sync engine (push mapping, duplicate/idempotent results,
  network interruption, expired token, two devices), sync controller (backoff,
  connectivity, session expiry), login, device setup, dashboard
  (tablet/phone, online/offline, subscription states), employee PIN (including
  pelayan sign-in), sync monitor and a full phone flow.
- Screenshots — generated from the widget tree, see above.
- `flutter build apk --debug` — succeeded: `build/app/outputs/flutter-apk/app-debug.apk`
  (Flutter 3.50.4, JDK 17, Android SDK platform 36 / build-tools 36.0.0,
  NDK 28.2.13676358). The Android project package is `id.devoz.devoz_pos`.

## Project structure

```
lib/
  app/        providers, router, DevozPosApp
  core/       api, auth, config, database, errors, network, storage, sync, utils
  features/   authentication, device, dashboard, sync_monitoring, shell,
              catalog, cart, orders
  shared/     theme, widgets, utilities
test/         unit tests (core/), widget tests (widget/), fakes & fixtures (support/)
tool/         screenshot capture
docs/         API_INTEGRATION.md, ARCHITECTURE.md, screenshots/
android/      Android project (applicationId id.devoz.devoz_pos)
```

## Backend dependencies and known limitations

The app uses only existing DevOz POS endpoints. Gaps in the current backend are
documented in `docs/API_INTEGRATION.md` §9; the ones that shape Phase 1:

- Device registration requires an owner token on the device (no self-pairing
  endpoint) and device tokens cannot be rotated or refreshed.
- `sync/pull` is a full snapshot without a version/delta, so the app hashes it
  to detect changes.
- There is no server-side shift snapshot or order history endpoint for
  devices; shift state is derived from local operations (full shift handling is
  Phase 3) and local SQLite is the only history on the device.
- No PIN login endpoint — PIN verification is local against the pulled hash.
- No receipt endpoint — receipt data will be built locally in Phase 3.

Operational notes:

- The Android debug APK was built with a local Flutter 3.50.4 + JDK 17 +
  Android SDK 36 toolchain; it was not installed on a device or emulator here.
- `docs/API_INTEGRATION.md` reflects the backend on `devoz-pos-web@main` at the
  time of writing.

## Roadmap

- **Phase 1 — Foundation:** setup, theme, navigation, API client,
  auth, device registration, SQLite, sync engine, shell.
- **Phase 2 — Catalog & orders (this PR):** product browsing/search,
  categories, modifier groups, cart, order creation and local persistence.
- **Phase 3 — Payment & shift:** open/close shift, cash in/out, payments
  (cash, QRIS, transfer), receipts.
- **Phase 4 — Offline sync hardening:** conflict resolution, monitoring.
- **Phase 5 — Testing & polish:** integration tests on device, Android build,
  UI refinement.
