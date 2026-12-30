import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/api/api_client.dart';
import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/api/devoz_api.dart';
import 'package:devoz_pos/core/config/app_config.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';

import '../support/fixtures.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

ResponseBody _json(Object body, int status) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

DevozApi _api(Future<ResponseBody> Function(RequestOptions options) handler) {
  final dio = Dio()..httpClientAdapter = _StubAdapter(handler);
  return DevozApi(ApiClient(dio: dio));
}

final Uri _origin = Uri.parse('https://pos.example.id');

void main() {
  group('DevozApi request shapes (API_INTEGRATION.md §3–§5)', () {
    test('login posts email + password to auth/login and reads the token', () async {
      late RequestOptions captured;
      final api = _api((options) async {
        captured = options;
        return _json({'token': ownerToken()}, 200);
      });

      final response = await api.login(
        origin: _origin,
        email: '  Owner@Example.ID ',
        password: 'rahasia123',
      );

      expect(response.token, isNotEmpty);
      expect(captured.method, 'POST');
      expect(captured.uri.toString(), 'https://pos.example.id/api/v1/auth/login');
      expect(captured.data, {'email': 'owner@example.id', 'password': 'rahasia123'});
      expect(captured.headers.containsKey('authorization'), isFalse);
    });

    test('listOutlets uses the owner bearer token and parses outlet fields', () async {
      late RequestOptions captured;
      final api = _api((options) async {
        captured = options;
        return _json([
          {
            'tenant_id': tenantId,
            'id': outletId,
            'name': 'Kopi Senja',
            'service_bp': 500,
            'tax_bp': 1000,
            'tax_inclusive': false,
            'round_to': 100,
            'receipt_footer': 'Terima kasih',
          },
        ], 200);
      });

      final outlets = await api.listOutlets(origin: _origin, ownerToken: 'owner-token');

      expect(captured.method, 'GET');
      expect(captured.uri.path, '/api/v1/outlets');
      expect(captured.headers['authorization'], 'Bearer owner-token');
      expect(outlets, hasLength(1));
      expect(outlets.single.id, outletId);
      expect(outlets.single.name, 'Kopi Senja');
      expect(outlets.single.serviceBp, 500);
      expect(outlets.single.taxBp, 1000);
      expect(outlets.single.taxInclusive, isFalse);
      expect(outlets.single.roundTo, 100);
    });

    test('createDevice posts outlet_id + name and parses id + one-time token', () async {
      late RequestOptions captured;
      final api = _api((options) async {
        captured = options;
        return _json({'id': deviceId, 'token': deviceToken()}, 200);
      });

      final result = await api.createDevice(
        origin: _origin,
        ownerToken: 'owner-token',
        outletId: outletId,
        name: 'Tablet Kasir',
      );

      expect(captured.method, 'POST');
      expect(captured.uri.path, '/api/v1/devices');
      expect(captured.headers['authorization'], 'Bearer owner-token');
      expect(captured.data, {'outlet_id': outletId, 'name': 'Tablet Kasir'});
      expect(result.id, deviceId);
      expect(result.token, isNotEmpty);
    });

    test('syncPull parses the full catalog snapshot from sync/pull', () async {
      late RequestOptions captured;
      final api = _api((options) async {
        captured = options;
        return _json(sampleCatalogJson(), 200);
      });

      final snapshot = await api.syncPull(origin: _origin, deviceToken: 'device-token');

      expect(captured.method, 'GET');
      expect(captured.uri.path, '/api/v1/sync/pull');
      expect(captured.headers['authorization'], 'Bearer device-token');
      expect(snapshot.outlet.name, 'Kopi Senja');
      expect(snapshot.products, hasLength(3));
      expect(snapshot.products.where((p) => p.active), hasLength(2));
      expect(snapshot.categories, hasLength(2));
      expect(snapshot.employees.first.pinHash, pin1234Hash);
      expect(snapshot.modifierGroups, hasLength(2));
      expect(snapshot.modifiers, hasLength(2));
      expect(snapshot.productGroups, hasLength(2));
      expect(snapshot.tables, hasLength(1));
      expect(snapshot.ingredients.single.stock, 420.0);
      expect(snapshot.recipes.single.qty, 18);
      expect(snapshot.modifierRecipes.single.qty, 9);
      expect(snapshot.subscription.state, 'active');
      expect(snapshot.subscription.graceDays, 7);
      expect(snapshot.subscription.until, DateTime.utc(2027, 1, 20));
    });

    test('syncPush sends ops verbatim and parses applied/duplicate/permanent results', () async {
      late RequestOptions captured;
      final api = _api((options) async {
        captured = options;
        return _json({
          'results': [
            {'id': 'op-1', 'ok': true, 'status': 'applied'},
            {'id': 'op-2', 'ok': true, 'status': 'duplicate'},
            {'id': 'op-3', 'ok': false, 'error': 'nominal melebihi sisa tagihan', 'retry': false},
            {'id': 'op-4', 'ok': false, 'error': 'kesalahan server', 'retry': true},
          ],
        }, 200);
      });

      final response = await api.syncPush(
        origin: _origin,
        deviceToken: 'device-token',
        ops: const [
          PushOperation(id: 'op-1', type: 'order.create', data: {'id': 'order-1'}),
          PushOperation(id: 'op-2', type: 'payment.add', data: {'id': 'pay-1', 'amount': 46200}),
          PushOperation(id: 'op-3', type: 'payment.add', data: {'id': 'pay-2'}),
          PushOperation(id: 'op-4', type: 'order.refund', data: {'id': 'refund-1'}),
        ],
      );

      expect(captured.method, 'POST');
      expect(captured.uri.path, '/api/v1/sync/push');
      expect(captured.headers['authorization'], 'Bearer device-token');
      expect(captured.data, {
        'ops': [
          {'id': 'op-1', 'type': 'order.create', 'data': {'id': 'order-1'}},
          {'id': 'op-2', 'type': 'payment.add', 'data': {'id': 'pay-1', 'amount': 46200}},
          {'id': 'op-3', 'type': 'payment.add', 'data': {'id': 'pay-2'}},
          {'id': 'op-4', 'type': 'order.refund', 'data': {'id': 'refund-1'}},
        ],
      });

      expect(response.results, hasLength(4));
      expect(response.results[0].ok, isTrue);
      expect(response.results[0].status, 'applied');
      expect(response.results[1].isDuplicate, isTrue);
      expect(response.results[2].ok, isFalse);
      expect(response.results[2].error, 'nominal melebihi sisa tagihan');
      expect(response.results[2].retry, isFalse);
      expect(response.results[3].retry, isTrue);
    });
  });

  group('error mapping', () {
    test('passes through the backend Indonesian error message', () async {
      final api = _api((options) async => _json({'error': 'email atau password salah'}, 401));

      await expectLater(
        api.login(origin: _origin, email: 'a@b.id', password: 'x'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.message, 'message', 'email atau password salah')
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue),
        ),
      );
    });

    test('maps 402 to subscriptionBlocked', () async {
      final api = _api(
        (options) async => _json(
          {'error': 'masa langganan sudah berakhir; hubungi pemilik untuk memperpanjang'},
          402,
        ),
      );

      await expectLater(
        api.syncPush(origin: _origin, deviceToken: 't', ops: const []),
        throwsA(isA<ApiException>().having((e) => e.isSubscriptionBlocked, 'isSubscriptionBlocked', isTrue)),
      );
    });

    test('falls back to a generic message for non-JSON server errors', () async {
      final api = _api(
        (options) async => ResponseBody.fromString('<html>gateway timeout</html>', 504),
      );

      await expectLater(
        api.listOutlets(origin: _origin, ownerToken: 't'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 504)
              .having((e) => e.message, 'message', 'Terjadi kesalahan di server.')
              .having((e) => e.isRetryableStatus, 'isRetryableStatus', isTrue),
        ),
      );
    });

    test('maps connection failures and timeouts to NetworkException', () async {
      final api = _api(
        (options) async => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ),
      );

      await expectLater(
        api.syncPull(origin: _origin, deviceToken: 't'),
        throwsA(isA<NetworkException>().having((e) => e.kind, 'kind', NetworkFailureKind.unreachable)),
      );

      final timeoutApi = _api(
        (options) async => throw DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
        ),
      );

      await expectLater(
        timeoutApi.syncPull(origin: _origin, deviceToken: 't'),
        throwsA(
          isA<NetworkException>()
              .having((e) => e.kind, 'kind', NetworkFailureKind.timeout)
              .having((e) => e.isTimeout, 'isTimeout', isTrue),
        ),
      );
    });

    test('rejects unexpected response shapes as ValidationException', () async {
      final api = _api((options) async => _json(['not', 'a', 'map'], 200));

      await expectLater(
        api.login(origin: _origin, email: 'a@b.id', password: 'x'),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('AppConfig.parseServerOrigin', () {
    test('accepts HTTPS origins and strips trailing slash', () {
      expect(AppConfig.parseServerOrigin('https://pos.restoran.id/')?.toString(), 'https://pos.restoran.id');
      expect(AppConfig.parseServerOrigin('pos.restoran.id')?.toString(), 'https://pos.restoran.id');
      expect(AppConfig.parseServerOrigin(' https://pos.restoran.id:8443 ').toString(), 'https://pos.restoran.id:8443');
    });

    test('allows HTTP only for loopback / emulator hosts', () {
      expect(AppConfig.parseServerOrigin('http://10.0.2.2:3000')?.toString(), 'http://10.0.2.2:3000');
      expect(AppConfig.parseServerOrigin('http://localhost:3000')?.toString(), 'http://localhost:3000');
      expect(AppConfig.parseServerOrigin('http://pos.restoran.id'), isNull);
    });

    test('rejects paths, queries, credentials and garbage', () {
      expect(AppConfig.parseServerOrigin('https://pos.restoran.id/dashboard'), isNull);
      expect(AppConfig.parseServerOrigin('https://pos.restoran.id?x=1'), isNull);
      expect(AppConfig.parseServerOrigin('https://user:pass@pos.restoran.id'), isNull);
      expect(AppConfig.parseServerOrigin('ftp://pos.restoran.id'), isNull);
      expect(AppConfig.parseServerOrigin(''), isNull);
      expect(AppConfig.parseServerOrigin('   '), isNull);
    });
  });
}
