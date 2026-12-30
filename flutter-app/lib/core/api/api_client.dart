import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:devoz_pos/core/config/app_config.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';

/// Thin JSON transport over Dio. Knows nothing about routes; [DevozApi] does.
class ApiClient {
  ApiClient({Dio? dio}) : _dio = dio ?? Dio() {
    _dio.options
      ..connectTimeout = AppConfig.connectTimeout
      ..sendTimeout = AppConfig.connectTimeout
      ..receiveTimeout = AppConfig.receiveTimeout
      ..responseType = ResponseType.json
      ..headers['content-type'] = 'application/json';
  }

  final Dio _dio;

  static const String _prefix = '${AppConfig.apiPrefix}/';

  Future<Object?> get({
    required Uri origin,
    required String path,
    String? bearerToken,
  }) {
    return _send(method: 'GET', origin: origin, path: path, bearerToken: bearerToken);
  }

  Future<Object?> post({
    required Uri origin,
    required String path,
    String? bearerToken,
    Map<String, dynamic>? body,
  }) {
    return _send(
      method: 'POST',
      origin: origin,
      path: path,
      bearerToken: bearerToken,
      body: body ?? const <String, dynamic>{},
    );
  }

  Future<Object?> _send({
    required String method,
    required Uri origin,
    required String path,
    String? bearerToken,
    Map<String, dynamic>? body,
  }) async {
    final uri = origin.replace(path: '$_prefix$path');
    try {
      final response = await _dio.request<Object?>(
        uri.toString(),
        data: body,
        options: Options(
          method: method,
          headers: {
            if (bearerToken != null) 'authorization': 'Bearer $bearerToken',
          },
        ),
      );
      return response.data;
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }
}

/// Maps transport failures onto the app's exception model.
///
/// HTTP responses keep the backend's `{ "error": "…" }` message so the UI can
/// show the server's own Indonesian explanation.
AppException mapDioException(DioException error) {
  final response = error.response;
  if (response != null) {
    final status = response.statusCode ?? 0;
    return ApiException(status, _extractMessage(response.data, status));
  }
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return const NetworkException(
        'Server tidak merespons. Periksa koneksi lalu coba lagi.',
        kind: NetworkFailureKind.timeout,
      );
    case DioExceptionType.connectionError:
      return const NetworkException('Tidak dapat terhubung ke server. Periksa koneksi internet.');
    case DioExceptionType.badCertificate:
      return const NetworkException('Sertifikat server tidak valid.');
    case DioExceptionType.cancel:
      return const NetworkException('Permintaan dibatalkan.');
    case DioExceptionType.badResponse:
      return const ApiException(0, 'Respons server tidak dikenali.');
    case DioExceptionType.unknown:
      return const NetworkException('Tidak dapat terhubung ke server. Periksa koneksi internet.');
  }
}

String _extractMessage(Object? data, int status) {
  if (data is Map && data['error'] is String) return data['error'] as String;
  if (data is String && data.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(data);
      if (decoded is Map && decoded['error'] is String) return decoded['error'] as String;
    } on FormatException {
      // Plain-text body, fall through to the default message.
    }
  }
  if (status == 401) return 'Sesi tidak valid. Silakan masuk lagi.';
  if (status == 403) return 'Akses ditolak server.';
  if (status == 404) return 'Data tidak ditemukan di server.';
  if (status == 409) return 'Terjadi konflik data di server.';
  if (status == 429) return 'Terlalu banyak percobaan. Coba lagi beberapa saat lagi.';
  if (status >= 500) return 'Terjadi kesalahan di server.';
  return 'Permintaan gagal (HTTP $status).';
}
