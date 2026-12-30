import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';

/// Node-generated scrypt vectors (`scryptSync(pin, salt, 32)` with default
/// cost N=16384, r=8, p=1) used to prove the Dart verifier matches the backend.
const String testSalt = '00112233445566778899aabbccddeeff';
const String pin1234Hash = '$testSalt:bd32905894891fff625cb7f496cbf8b7f9ef0cee823bd0aceda87857c65a77d9';
const String pin999999Hash = '$testSalt:146606e00db49a71a31abb289134110ff67d1e4f3dbf0a201d433a4025b71b4b';

const String tenantId = '11111111-1111-4111-8111-111111111111';
const String outletId = '22222222-2222-4222-8222-222222222222';
const String deviceId = '33333333-3333-4333-8333-333333333333';
const String otherDeviceId = '44444444-4444-4444-8444-444444444444';

const String kasirId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const String ownerEmployeeId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const String pelayanId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const String inactiveKasirId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

const String coffeeProductId = '55555555-5555-4555-8555-555555555555';
const String teaProductId = '66666666-6666-4666-8666-666666666666';
const String icedProductId = '77777777-7777-4777-8777-777777777777';
const String foodCategoryId = '88888888-8888-4888-8888-888888888888';
const String drinkCategoryId = '99999999-9999-4999-8999-999999999999';

final DateTime fixedNow = DateTime.utc(2026, 12, 30, 8, 15);

/// Builds an unsigned token with the backend's `base64url(payload).sig` shape.
String buildToken(Map<String, dynamic> payload, {String signature = 'fake-signature'}) {
  final encoded = base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '');
  return '$encoded.$signature';
}

String deviceToken({
  String device = deviceId,
  String outlet = outletId,
  String tenant = tenantId,
  DateTime? expiresAt,
}) {
  return buildToken({
    't': tenant,
    'role': 'device',
    'o': outlet,
    'd': device,
    'exp': (expiresAt ?? fixedNow.add(const Duration(days: 300))).millisecondsSinceEpoch,
  });
}

String ownerToken({DateTime? expiresAt}) {
  return buildToken({
    't': tenantId,
    'role': 'owner',
    'u': 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',
    'v': 1,
    'exp': (expiresAt ?? fixedNow.add(const Duration(days: 7))).millisecondsSinceEpoch,
  });
}

DeviceSession testSession({
  String device = deviceId,
  String outlet = outletId,
  String token = '',
  DateTime? expiresAt,
  String deviceName = 'Tablet Kasir',
  String outletName = 'Kopi Senja',
  String baseUrl = 'https://pos.example.id',
}) {
  return DeviceSession(
    baseUrl: baseUrl,
    token: token.isNotEmpty ? token : deviceToken(device: device, outlet: outlet, expiresAt: expiresAt),
    tenantId: tenantId,
    deviceId: device,
    outletId: outlet,
    deviceName: deviceName,
    outletName: outletName,
    boundAt: fixedNow.subtract(const Duration(days: 10)),
    expiresAt: expiresAt ?? fixedNow.add(const Duration(days: 300)),
  );
}

Map<String, dynamic> sampleCatalogJson({int coffeePrice = 20000}) {
  return {
    'outlet': {
      'id': outletId,
      'tenant_id': tenantId,
      'name': 'Kopi Senja',
      'service_bp': 500,
      'tax_bp': 1000,
      'tax_inclusive': false,
      'round_to': 100,
      'receipt_footer': 'Terima kasih sudah mampir!',
    },
    'categories': [
      {'tenant_id': tenantId, 'id': foodCategoryId, 'name': 'Makanan', 'active': true},
      {'tenant_id': tenantId, 'id': drinkCategoryId, 'name': 'Minuman', 'active': true},
    ],
    'products': [
      {
        'tenant_id': tenantId,
        'id': coffeeProductId,
        'category_id': drinkCategoryId,
        'name': 'Kopi Susu',
        'sku': 'KS-01',
        'price': coffeePrice,
        'image_url': null,
        'active': true,
      },
      {
        'tenant_id': tenantId,
        'id': teaProductId,
        'category_id': drinkCategoryId,
        'name': 'Teh Tarik',
        'sku': 'TT-01',
        'price': 15000,
        'image_url': null,
        'active': true,
      },
      {
        'tenant_id': tenantId,
        'id': icedProductId,
        'category_id': drinkCategoryId,
        'name': 'Menu Lama',
        'sku': 'ML-01',
        'price': 10000,
        'image_url': null,
        'active': false,
      },
    ],
    'tables': [
      {'tenant_id': tenantId, 'id': 'table-1', 'outlet_id': outletId, 'area': 'Indoor', 'name': 'Meja 1', 'active': true},
    ],
    'employees': [
      {'id': kasirId, 'name': 'Sari', 'role': 'kasir', 'active': true, 'pin_hash': pin1234Hash},
      {'id': ownerEmployeeId, 'name': 'Budi Owner', 'role': 'owner', 'active': true, 'pin_hash': pin999999Hash},
      {'id': pelayanId, 'name': 'Andi Pelayan', 'role': 'pelayan', 'active': true, 'pin_hash': pin1234Hash},
      {'id': inactiveKasirId, 'name': 'Kasir Lama', 'role': 'kasir', 'active': false, 'pin_hash': pin1234Hash},
    ],
    'modifierGroups': [
      {'tenant_id': tenantId, 'id': 'group-size', 'name': 'Ukuran', 'min_select': 1, 'max_select': 1, 'active': true},
      {'tenant_id': tenantId, 'id': 'group-extra', 'name': 'Tambahan', 'min_select': 0, 'max_select': 2, 'active': true},
    ],
    'modifiers': [
      {'tenant_id': tenantId, 'id': 'mod-large', 'group_id': 'group-size', 'name': 'Large', 'price': 5000, 'active': true},
      {'tenant_id': tenantId, 'id': 'mod-shot', 'group_id': 'group-extra', 'name': 'Extra Shot', 'price': 7000, 'active': true},
    ],
    'productGroups': [
      {'product_id': coffeeProductId, 'group_id': 'group-size'},
      {'product_id': coffeeProductId, 'group_id': 'group-extra'},
    ],
    'ingredients': [
      {'id': 'ing-bean', 'name': 'Biji kopi', 'unit': 'gram', 'min_qty': 500, 'active': true, 'stock': 420.0},
    ],
    'recipes': [
      {'product_id': coffeeProductId, 'ingredient_id': 'ing-bean', 'qty': 18},
    ],
    'modifierRecipes': [
      {'modifier_id': 'mod-shot', 'ingredient_id': 'ing-bean', 'qty': 9},
    ],
    'subscription': {
      'plan': 'kasir',
      'until': '2027-01-20T00:00:00.000Z',
      'grace_until': '2027-01-27T00:00:00.000Z',
      'grace_days': 7,
      'state': 'active',
      'days_left': 21,
    },
  };
}

CatalogSnapshot sampleCatalogSnapshot({int coffeePrice = 20000}) {
  return CatalogSnapshot.fromJson(sampleCatalogJson(coffeePrice: coffeePrice));
}

AppDatabase openMemoryDatabase() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}

/// Seeds the cached catalog through the real pull path (tables + metadata).
Future<void> seedCatalog(AppDatabase db, {DateTime? now, int coffeePrice = 20000}) async {
  final catalog = CatalogRepository(db, clock: () => now ?? fixedNow);
  await catalog.replaceCatalog(sampleCatalogSnapshot(coffeePrice: coffeePrice));
}
