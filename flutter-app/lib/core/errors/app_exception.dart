sealed class AppException implements Exception {
  const AppException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

enum NetworkFailureKind { unreachable, timeout }

class NetworkException extends AppException {
  const NetworkException(super.message, {this.kind = NetworkFailureKind.unreachable});

  final NetworkFailureKind kind;

  bool get isTimeout => kind == NetworkFailureKind.timeout;
}

class ApiException extends AppException {
  const ApiException(this.statusCode, super.message);

  final int statusCode;

  bool get isUnauthorized => statusCode == 401;
  bool get isSubscriptionBlocked => statusCode == 402;
  bool get isForbidden => statusCode == 403;

  bool get isRetryableStatus => statusCode >= 500 || statusCode == 408 || statusCode == 429;
}

class ValidationException extends AppException {
  const ValidationException(super.message);
}

class StorageException extends AppException {
  const StorageException(super.message);
}

class SessionException extends AppException {
  const SessionException(super.message);
}
